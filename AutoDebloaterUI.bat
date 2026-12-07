@echo off
chcp 65001 >nul
set "SELF=%~f0"
set "SRC_DIR=%~dp0"
set "RAW_ARGS=%*"
set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "PS_EXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"

:: 1. Проверка прав администратора (с сохранением CLI-аргументов и возвратом кода в /silent)
net session >nul 2>&1
if %errorLevel% neq 0 (
    "%PS_EXE%" -NoProfile -WindowStyle Hidden -Command "$a=''+$env:RAW_ARGS; $sil=($a -match '(^|\s)[/-](silent|quiet)(\s|$)'); $p=if([string]::IsNullOrWhiteSpace($a)){Start-Process -FilePath $env:SELF -Verb RunAs -PassThru}else{Start-Process -FilePath $env:SELF -ArgumentList $a -Verb RunAs -PassThru}; if($sil -and $p){$p.WaitForExit(); exit $p.ExitCode}"
    exit /b %errorLevel%
)

:: 2. Безопасное извлечение в защищённую случайную папку %TEMP% администратора (без ProgramData) и запуск
"%PS_EXE%" -NoProfile -WindowStyle Hidden -Command "$base=$env:TEMP; if(-not $base -or -not [IO.Directory]::Exists($base)){$base=Join-Path $env:SystemRoot 'Temp'}; $wd=Join-Path $base ('ADUI_'+[guid]::NewGuid().ToString('N').Substring(0,10)); [void][IO.Directory]::CreateDirectory($wd); foreach($fn in @('config.json','winutil.ps1','settings.json','exclude_profiles.txt')){$s=Join-Path $env:SRC_DIR $fn; if([IO.File]::Exists($s)){[IO.File]::Copy($s,(Join-Path $wd $fn),$true)}}; $u8=[Text.UTF8Encoding]::new($false); [IO.File]::WriteAllText((Join-Path $wd 'src_path.txt'),(''+$env:SRC_DIR),$u8); [IO.File]::WriteAllText((Join-Path $wd 'src_file.txt'),(''+$env:SELF),$u8); [IO.File]::WriteAllText((Join-Path $wd 'cli_args.txt'),(''+$env:RAW_ARGS),$u8); $raw=[IO.File]::ReadAllText($env:SELF,[Text.Encoding]::UTF8); $m=[char]10+'###PS_START###'; $idx=$raw.IndexOf($m); if($idx -lt 0){Add-Type -AssemblyName PresentationFramework; [System.Windows.MessageBox]::Show('Failed to extract AutoDebloaterUI script.','Error','OK','Error'); exit 2}; $body=$raw.Substring($idx+$m.Length).TrimStart([char]13,[char]10); $psFile=Join-Path $wd 'AutoDebloaterUI_GUI.ps1'; [IO.File]::WriteAllText($psFile,$body,[Text.UTF8Encoding]::new($true)); $sil=((''+$env:RAW_ARGS) -match '(^|\s)[/-](silent|quiet)(\s|$)'); $al=@('-NoProfile','-ExecutionPolicy','Bypass','-STA','-WindowStyle','Hidden','-File',$psFile); if($sil){$p=Start-Process -FilePath $env:PS_EXE -ArgumentList $al -WindowStyle Hidden -Wait -PassThru; exit $p.ExitCode}else{Start-Process -FilePath $env:PS_EXE -ArgumentList $al -WindowStyle Hidden; exit 0}"
exit /b %errorLevel%

###PS_START###
$sysDrive       = if ($env:SystemDrive) { $env:SystemDrive } else { 'C:' }
$sysDriveLetter = $sysDrive.TrimEnd(':')
$sysRoot        = if ($env:SystemRoot) { $env:SystemRoot } else { "$sysDrive\Windows" }
Set-Location "$sysDrive\"

$appVersion       = '1.4.1'
$repoOwner        = 'HowToCode26'
$repoName         = 'AutoDebloaterUI'
$workDir          = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
$cfgPath          = Join-Path $workDir 'config.json'
$localWinUtilPath = Join-Path $workDir 'winutil.ps1'
$settingsWorkPath = Join-Path $workDir 'settings.json'
$hasConfig        = Test-Path -LiteralPath $cfgPath
$hasLocalWinUtil  = Test-Path -LiteralPath $localWinUtilPath
$hasSavedSettings = Test-Path -LiteralPath $settingsWorkPath

# Сведения об ОС и компьютере (Win 10 vs Win 11)
$cvReg       = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
$osBuild     = if ($cvReg -and $cvReg.CurrentBuildNumber) { [int]$cvReg.CurrentBuildNumber } else { [Environment]::OSVersion.Version.Build }
$osDispVer   = if ($cvReg -and $cvReg.DisplayVersion) { $cvReg.DisplayVersion } elseif ($cvReg -and $cvReg.ReleaseId) { $cvReg.ReleaseId } else { '' }
$isWin11     = ($osBuild -ge 22000)
$osShortName = if ($isWin11) { ("Windows 11 $osDispVer").Trim() } else { ("Windows 10 $osDispVer").Trim() }
$pcName      = $env:COMPUTERNAME
$freeGBStart = try { [math]::Round(((Get-PSDrive -Name $sysDriveLetter -ErrorAction Stop).Free / 1GB), 1) } catch { 0 }

# Чтение исходного пути и аргументов командной строки
$srcMode = 'local'
$srcPath = ''
$srcFile = Join-Path $workDir 'src_path.txt'
if (Test-Path -LiteralPath $srcFile) {
    $rawSrc = Get-Content -LiteralPath $srcFile -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if ($rawSrc) {
        $srcPath = $rawSrc.Trim()
        if ($srcPath -like '\\*') {
            $srcMode = 'network'
        } elseif ($srcPath.Length -ge 2 -and $srcPath[1] -eq ':') {
            try {
                $di = New-Object System.IO.DriveInfo($srcPath.Substring(0, 2))
                if ($di.DriveType -eq [System.IO.DriveType]::Removable) {
                    $srcMode = 'usb'
                } elseif ($di.DriveType -eq [System.IO.DriveType]::Network) {
                    $srcMode = 'network'
                }
            } catch {}
        }
    }
}

$srcFullPath = ''
$srcFullFile = Join-Path $workDir 'src_file.txt'
if (Test-Path -LiteralPath $srcFullFile) {
    $rawFull = Get-Content -LiteralPath $srcFullFile -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if ($rawFull) { $srcFullPath = $rawFull.Trim() }
}
if (-not $srcFullPath -and $srcPath) {
    $srcFullPath = Join-Path $srcPath 'AutoDebloaterUI.bat'
}

$cliRaw  = ''
$cliFile = Join-Path $workDir 'cli_args.txt'
if (Test-Path -LiteralPath $cliFile) {
    $tmpCli = Get-Content -LiteralPath $cliFile -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
    if ($tmpCli) { $cliRaw = $tmpCli.Trim() }
}
$cliTokens = @()
if ($cliRaw) {
    $cliTokens = @($cliRaw -split '\s+' | ForEach-Object { $_.Trim().TrimStart('/', '-').ToLower() } | Where-Object { $_ })
}
$cliSilent     = ($cliTokens -contains 'silent') -or ($cliTokens -contains 'quiet')
$cliAutoStart  = ($cliTokens -contains 'autostart')
$cliAudit      = ($cliTokens -contains 'audit')
$cliNoShutdown = ($cliTokens -contains 'noshutdown')
$cliReboot     = ($cliTokens -contains 'reboot') -or ($cliTokens -contains 'restart')
$cliShutdown   = ($cliTokens -contains 'shutdown')
$cliNoUpdate   = ($cliTokens -contains 'noupdate')
$cliWinSxS     = ($cliTokens -contains 'winsxs')
$cliRepair     = ($cliTokens -contains 'repair')
$cliWallpaper   = ($cliTokens -contains 'wallpaper')
$cliNoOneDrive  = ($cliTokens -contains 'noonedrive')
$cliAppCaches   = ($cliTokens -contains 'appcaches')
$cliCleanStale  = ($cliTokens -contains 'cleanstale')
$cliStaleDays   = 180
foreach ($tk in $cliTokens) {
    if ($tk -match '^cleanstale[:=](\d+)$') {
        $cliCleanStale = $true
        $parsedD = [int]$matches[1]
        if ($parsedD -ge 1) { $cliStaleDays = $parsedD }
    }
}
$cliNoPass      = ($cliTokens -contains 'nopass')
$cliClassPower  = ($cliTokens -contains 'classpower')
$cliDomainSync  = ($cliTokens -contains 'domainsync')
$cliNoInventory = ($cliTokens -contains 'noinventory')
$cliLatvian     = ($cliTokens -contains 'lv') -or ($cliTokens -contains 'latvian')
$cliKbdReplace = ($cliTokens -contains 'kbdreplace')
$cliKbdRaw     = ''
foreach ($tk in $cliTokens) {
    if ($tk -match '^kbd[:=](.+)$') { $cliKbdRaw = $matches[1].Trim() }
}
$cliPreset     = $null
if ($cliTokens -contains 'full') { $cliPreset = 'full' }
elseif ($cliTokens -contains 'clean') { $cliPreset = 'clean' }
elseif (($cliTokens -contains 'safe') -or ($cliTokens -contains 'recommended')) { $cliPreset = 'safe' }


# Каталог популярных раскладок клавиатуры (Windows KLID + Language Tag + InputMethodTip)
$kbdCatalog = @(
    @{ Id = 'lv-std';    Tag = 'lv-LV'; Klid = '00020426'; Tip = '0426:00020426'; Short = 'LV (Std)';    NameRU = 'Латышский (стандартный)';      NameEN = 'Latvian (Standard)' },
    @{ Id = 'lv-qwerty'; Tag = 'lv-LV'; Klid = '00010426'; Tip = '0426:00010426'; Short = 'LV (QWERTY)'; NameRU = 'Латышский (QWERTY)';           NameEN = 'Latvian (QWERTY)' },
    @{ Id = 'en-us';     Tag = 'en-US'; Klid = '00000409'; Tip = '0409:00000409'; Short = 'EN (US)';     NameRU = 'Английский (США)';             NameEN = 'English (US)' },
    @{ Id = 'en-gb';     Tag = 'en-GB'; Klid = '00000809'; Tip = '0809:00000809'; Short = 'EN (UK)';     NameRU = 'Английский (Великобритания)';  NameEN = 'English (UK)' },
    @{ Id = 'ru';        Tag = 'ru-RU'; Klid = '00000419'; Tip = '0419:00000419'; Short = 'RU';          NameRU = 'Русский';                      NameEN = 'Russian' },
    @{ Id = 'lt';        Tag = 'lt-LT'; Klid = '00010427'; Tip = '0427:00010427'; Short = 'LT';          NameRU = 'Литовский';                    NameEN = 'Lithuanian' },
    @{ Id = 'et';        Tag = 'et-EE'; Klid = '00000425'; Tip = '0425:00000425'; Short = 'ET';          NameRU = 'Эстонский';                    NameEN = 'Estonian' },
    @{ Id = 'uk';        Tag = 'uk-UA'; Klid = '00020422'; Tip = '0422:00020422'; Short = 'UK';          NameRU = 'Украинский';                   NameEN = 'Ukrainian' },
    @{ Id = 'de';        Tag = 'de-DE'; Klid = '00000407'; Tip = '0407:00000407'; Short = 'DE';          NameRU = 'Немецкий';                     NameEN = 'German' },
    @{ Id = 'fr';        Tag = 'fr-FR'; Klid = '0000040C'; Tip = '040C:0000040C'; Short = 'FR';          NameRU = 'Французский';                  NameEN = 'French' },
    @{ Id = 'es';        Tag = 'es-ES'; Klid = '0000040A'; Tip = '040A:0000040A'; Short = 'ES';          NameRU = 'Испанский';                    NameEN = 'Spanish' },
    @{ Id = 'pl';        Tag = 'pl-PL'; Klid = '00000415'; Tip = '0415:00000415'; Short = 'PL';          NameRU = 'Польский';                     NameEN = 'Polish' },
    @{ Id = 'it';        Tag = 'it-IT'; Klid = '00000410'; Tip = '0410:00000410'; Short = 'IT';          NameRU = 'Итальянский';                  NameEN = 'Italian' },
    @{ Id = 'pt-br';     Tag = 'pt-BR'; Klid = '00000416'; Tip = '0416:00000416'; Short = 'PT (BR)';     NameRU = 'Португальский (Бразилия)';     NameEN = 'Portuguese (Brazil)' },
    @{ Id = 'tr';        Tag = 'tr-TR'; Klid = '0000041F'; Tip = '041F:0000041F'; Short = 'TR';          NameRU = 'Турецкий (Q)';                 NameEN = 'Turkish (Q)' }
)
$kbdById = @{}
foreach ($itemK in $kbdCatalog) { $kbdById[$itemK.Id] = $itemK }

# Автоподбор стартового набора клавиатур по региону Windows (перекрывается settings.json и CLI)
$regIso = try { [System.Globalization.RegionInfo]::CurrentRegion.TwoLetterISORegionName.ToUpper() } catch { '' }
$initKbdLayouts = switch ($regIso) {
    'LV' { @('lv-std') }
    'LT' { @('lt', 'en-us') }
    'EE' { @('et', 'en-us') }
    'RU' { @('en-us', 'ru') }
    'UA' { @('en-us', 'uk') }
    'DE' { @('de') }
    'AT' { @('de') }
    'FR' { @('fr') }
    'ES' { @('es') }
    'PL' { @('pl') }
    'IT' { @('it') }
    'BR' { @('pt-br') }
    'TR' { @('tr') }
    'GB' { @('en-gb') }
    default { @('en-us') }
}
$initKbdDefault = $initKbdLayouts[0]

# Автоопределение языка системы (RU для русской Windows, EN для всех остальных)
$uiIso       = [System.Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName.ToLower()
$initialLang = if ($uiIso -eq 'ru') { 'RU' } else { 'EN' }

# Загрузка пользовательских настроек из settings.json (если лежит рядом со скриптом)
$savedSettings = $null
if ($hasSavedSettings) {
    try {
        $savedSettings = Get-Content -LiteralPath $settingsWorkPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($savedSettings -and $savedSettings.Lang -and ($savedSettings.Lang -eq 'RU' -or $savedSettings.Lang -eq 'EN')) {
            $initialLang = $savedSettings.Lang
        }
    } catch {
        $savedSettings = $null
        $hasSavedSettings = $false
    }
}

# Словарь локализации (RU / EN)
$L = @{
    RU = @{
        Title            = 'AutoDebloaterUI'
        SysInfoFmt       = '{0}  |  {1} (Build {2})  |  Свободно на {3} {4} ГБ'
        CfgAuto          = 'WinUtil: Авто (config.json)'
        CfgInter         = 'WinUtil: Интерактивный'
        CfgLocalTag      = ' + локальный winutil.ps1'
        BadgeUsb         = 'Запущено из %TEMP% админа — флешку можно вынимать'
        BadgeLocal       = 'Автономный режим (%TEMP% админа)'
        BadgeNet         = 'Сетевой запуск — автономная копия в %TEMP%'
        Step1Title       = '1. Система / WinUtil'
        Step2Title       = '2. Профили'
        Step3Title       = '3. Очистка / Сервис'
        Step4Title       = '4. Завершение'
        StateWait        = 'Ожидание'
        StateRun         = 'Выполняется...'
        StateDone        = 'Готово'
        StateSkip        = 'Пропущено'
        StateCancel      = 'Отменено'
        OptHeader        = 'Параметры запуска'
        OptHint          = 'Наведите на (?) для описания  •  Клик по версии проверит обновления  •  CLI: /safe /full /clean /audit /silent'
        PresetSafe       = 'Рекомендуемые'
        PresetFull       = 'Полный (IT)'
        PresetClean      = 'Только очистка'
        BtnSavePreset    = 'Запомнить выбор'
        BtnPresetSaved   = 'Сохранено!'
        ChkRestore       = 'Создать точку восстановления системы перед началом'
        ChkWinUtil       = 'Запустить Chris Titus WinUtil (онлайн + офлайн-подхват winutil.ps1)'
        ChkPolicies      = 'Закрепить системные политики HKLM (реклама, Copilot, виджеты/новости, OOBE)'
        ChkProvisioned   = 'Удалить рекламные UWP-приложения и Copilot (текущие и новые профили)'
        ChkHiber         = 'Отключить гибернацию и «Быстрый запуск» (powercfg /h off)'
        ChkProfiles      = 'Деблоат всех профилей (адаптивно под Win 10/11 + проверка записи + автозагрузка)'
        ChkVisuals       = 'Упростить визуальные эффекты и анимации интерфейса (8 твиков)'
        ChkBrowsers      = 'Очистить Temp и кэш браузеров (Chrome, Edge, Brave, Opera, Vivaldi, Yandex, Firefox)'
        ChkHistory       = 'Удалить историю посещений браузеров (пароли и закладки сохраняются)'
        ChkSysClean      = 'Очистить Корзину, Windows Update, Delivery Optimization, Windows\Temp и дампы сбоев'
        ChkWinSxS        = 'Очистить хранилище компонентов WinSxS (DISM StartComponentCleanup)'
        ChkNetPrint      = 'Сбросить кэш DNS и очистить очередь спулера печати (Print Spooler)'
        ChkSfcDism       = 'Проверить и восстановить целостность Windows (DISM RestoreHealth + SFC)'
        ChkShutdown      = 'Автоматически выключить ПК через 20 секунд после завершения'
        TipRestore       = "Создаёт точку восстановления Windows (Checkpoint-Computer) на системном диске перед изменениями.`n`nЕсли точка уже создавалась за последние 24 часа, скрипт запишет предупреждение и продолжит работу."
        TipWinUtil       = "Проверяет доступ к christitus.com (TLS 1.2) и запускает официальный Chris Titus WinUtil (если интернета нет — автоматически подхватывает локальный winutil.ps1).`n`nВ авторежиме (с config.json — 19 твиков) в фоне выполняет:`n• Телеметрия и приватность: режет телеметрию Windows и задачи сбора данных, журнал действий (Activity History), геолокацию и подгрузку утилит из BIOS (WPBT);`n• Службы, ОЗУ и диск: переводит десятки некритичных служб в «Вручную», объединяет процессы svchost.exe, отключает P2P-раздачу обновлений (Delivery Optimization), индексацию поиска (WSearch) и чистит системный Temp;`n• Интерфейс и Проводник: убирает веб-поиск Bing и Store из «Пуска», отключает автоопределение типа папок, виджеты/новости и упрощает визуальные эффекты (Win 11: классическое меню ПКМ и «Завершить задачу»);`n• Приложения и Edge: запрещает автоустановку рекламных приложений, фоновые UWP и вырезает телеметрию, рекламу и ассистента покупок внутри Edge.`n`nЕсли рядом нет config.json — откроется интерактивное окно WinUtil."
        TipPolicies      = "Записывает машинные политики в HKLM\SOFTWARE\Policies и сразу проверяет их чтением [VERIFIED]:`n• запрещает автоустановку потребительских приложений и советы (CloudContent);`n• отключает Copilot (WindowsCopilot);`n• отключает виджеты на Windows 11 или «Новости и интересы» на Windows 10;`n• отключает фоновый режим, ускорение запуска и боковую панель Chromium Edge (4 политики без затрагивания WebView2);`n• отключает экран «Давайте завершим настройку устройства» после обновлений.`n`nПолитики действуют сразу для всех текущих и будущих пользователей и устойчивы к обновлениям Windows."
        TipProvisioned   = "Удаляет рекламные UWP-пакеты из образа системы (Remove-AppxProvisionedPackage) и у всех текущих пользователей (Remove-AppxPackage -AllUsers): Microsoft.Copilot, Microsoft.BingSearch, Clipchamp, Bing News/Weather, Solitaire, GetStarted, Office Hub, People, To Do, Feedback Hub, Zune Video, потребительский Teams.`n`nStore, Xbox, Калькулятор, Ножницы и Фото не затрагиваются."
        TipHiber         = "Выполняет powercfg /h off — отключает гибернацию и «Быстрый запуск», удаляя hiberfil.sys (освобождает 3–12 ГБ).`n`nПо умолчанию снято, чтобы не отключать гибернацию на личных ноутбуках."
        TipProfiles      = "Проходит по всем профилям пользователей (включая шаблон Default, пропуская служебные defaultuser0/TEMP/.bak) с 3 попытками загрузки занятых кустов реестра и контрольной проверкой [VERIFIED]:`n• отключает фоновые приложения, рекламный ID, 9 флагов ContentDeliveryManager и экран OOBE;`n• на Windows 11: скрывает виджеты, кнопку Copilot и возвращает классическое меню ПКМ;`n• завершает активные OneDrive/Teams/Edge и удаляет их записи из автозагрузки профилей."
        TipVisuals       = "Отключает лишние анимации окон и панели задач, тени значков, Aero Peek, уменьшает задержку меню и отключает показ содержимого окна при перетаскивании (DragFullWindows = 0).`n`nПо умолчанию снято — удобно включать на офисных и слабых ПК."
        TipBrowsers      = "Закрывает поддерживаемые браузеры и очищает AppData\Local\Temp и кэши во всех профилях для Chrome, Edge, Brave, Opera / Opera GX, Vivaldi, Yandex Browser и Firefox.`n`nПароли, закладки, история, куки и расширения НЕ удаляются."
        TipHistory       = "Удаляет файлы истории посещений в Chromium-браузерах (Chrome, Edge, Brave, Opera, Vivaldi, Yandex) во всех профилях.`n`nПароли, закладки и куки сохраняются. История Firefox намеренно пропускается, чтобы не повредить закладки в places.sqlite."
        TipSysClean      = "Выполняет безопасную системную очистку на системном диске (личные файлы не затрагиваются):`n• очищает Корзину всех пользователей;`n• неблокирующе останавливает wuauserv, bits и UsoSvc (до 15 сек без зависаний), очищает SoftwareDistribution\Download и возвращает службы обратно;`n• очищает кэш Delivery Optimization;`n• удаляет временные файлы и отчёты сбоев: Windows\Temp, Minidump, MEMORY.DMP, отчёты WER и CrashDumps в профилях."
        TipWinSxS        = "Запускает DISM /Online /Cleanup-Image /StartComponentCleanup для удаления устаревших версий системных компонентов в папке WinSxS.`n`nОбычно освобождает 2–10 ГБ на давно работающих ПК, но может занять 3–10 минут, поэтому по умолчанию снято."
        TipNetPrint      = "Выполняет профилактику сети и печати:`n• сбрасывает DNS-кэш (ipconfig /flushdns);`n• останавливает службу «Диспетчер печати» (Spooler), удаляет зависшие задания в System32\spool\PRINTERS и запускает службу обратно."
        TipSfcDism       = "Запускает полную проверку и восстановление системных файлов Windows:`n• DISM /Online /Cleanup-Image /RestoreHealth;`n• sfc /scannow.`n`nПроцесс может занять 10–25 минут — используйте на проблемных или подтормаживающих машинах."
        TipShutdown      = "После завершения запускает 20-секундный таймер выключения ПК, чтобы все политики и изменения реестра вступили в силу. Выключение можно отменить одной кнопкой."
        StatProfiles     = 'Профили: {0}'
        StatFreed        = 'Освобождено: {0}'
        UnitMB           = 'МБ'
        UnitGB           = 'ГБ'
        BtnStart         = 'Запустить'
        BtnAudit         = 'Аудит ПК'
        BtnAuditing      = 'Аудит...'
        BtnRunning       = 'Выполняется...'
        BtnFinished      = 'Завершено'
        BtnCopyLog       = 'Копировать лог'
        BtnCopied        = 'Скопировано!'
        BtnSaveLog       = 'Сохранить лог'
        BtnClose         = 'Закрыть'
        BtnCancelShut    = 'Отменить выключение ({0}с)'
        StReady          = 'Готов к работе. Выберите пресет или пункты и нажмите «Запустить» (или «Аудит ПК»).'
        StLoadedSettings = 'Загружен сохранённый набор опций (settings.json). Нажмите «Запустить» или измените выбор.'
        StSettingsSaved  = 'Выбор сохранён в settings.json рядом со скриптом.'
        StSettingsErr    = 'Не удалось записать settings.json (исходная папка недоступна или только для чтения).'
        StNoOpt          = 'Не выбран ни один пункт. Отметьте нужные опции и нажмите «Запустить».'
        StAuditRun       = 'Аудит ПК (только чтение): проверка политик, профилей и диска...'
        StAuditDone      = 'Аудит завершён (изменения не вносились). Изучите отчёт или нажмите «Запустить».'
        StAuditErr       = 'Аудит завершился с ошибкой — подробности в логе.'
        StRestore        = 'Этап 1/3: Создание точки восстановления системы...'
        StStep1          = 'Этап 1/3: Запуск Chris Titus WinUtil...'
        StPolicies       = 'Этап 1/3: Применение и проверка системных политик HKLM...'
        StProvisioned    = 'Этап 1/3: Очистка рекламных Provisioned UWP-пакетов...'
        StHiber          = 'Этап 1/3: Отключение гибернации (powercfg /h off)...'
        StStep2Scan      = 'Этап 2/3: Сканирование профилей пользователей...'
        StStep2Prof      = 'Этап 2/3: Профиль [{0}] ({1} из {2})...'
        StStep3          = 'Этап 3/3: Системная очистка диска (Корзина, Windows Update)...'
        StWinSxS         = 'Этап 3/3: Очистка WinSxS (DISM StartComponentCleanup)...'
        StNetPrint       = 'Этап 3/3: Сброс DNS-кэша и спулера печати...'
        StSfcDism        = 'Этап 3/3: Восстановление целостности (DISM RestoreHealth + SFC)...'
        StDoneShut       = 'Готово! Выключение ПК через {0} сек...'
        StDoneStay       = 'Все выбранные задачи успешно выполнены!'
        StShutNow        = 'Выключение компьютера...'
        StShutCancel     = 'Выключение отменено. Можно сохранить лог или закрыть окно.'
        StLogSaved       = 'Лог сохранён: {0}'
        LogHeader        = '=== AutoDebloaterUI v{0} | {1} | {2} (Build {3}) | Свободно на {4} {5} ГБ ==='
        LogShutCancel    = 'Выключение ПК отменено пользователем.'
        LogRestoreStart  = '[1/3] Создание точки восстановления Windows...'
        LogRestoreOk     = '  [OK] Точка восстановления успешно создана.'
        LogRestoreWarn   = '  [WARN] Не удалось создать точку восстановления: {0}'
        LogWinCheckNet   = '[1/3] Проверка подключения к christitus.com (TLS 1.2)...'
        LogWinNoNet      = '  [WARN] Нет доступа к christitus.com и локальный winutil.ps1 не найден. WinUtil пропущен.'
        LogWinOffline    = '  [INFO] Нет доступа к christitus.com — запуск локальной копии winutil.ps1...'
        LogWinAuto       = '[1/3] Запуск WinUtil в авторежиме по config.json...'
        LogWinInter      = '[1/3] config.json не найден — запуск WinUtil в интерактивном окне...'
        LogPolStart      = '[1/3] Закрепление системных политик HKLM ({0})...'
        LogPolOk         = '  [VERIFIED] Системные политики HKLM: записано {0}/{1}, подтверждено {2}/{1}.'
        LogPolWarn       = '  [WARN] Политики HKLM: записано {0}/{1}, подтверждено {2}/{1}.'
        LogProvStart     = '[1/3] Поиск и удаление рекламных Provisioned UWP-пакетов...'
        LogProvRem       = '  -> Удалён Provisioned-пакет: {0}'
        LogProvDone      = '  [OK] Удалено UWP-пакетов: Provisioned={0}, у существующих пользователей={1}'
        LogHiber         = '[1/3] Отключение гибернации и быстрого запуска (powercfg /h off)...'
        LogStep1Skip     = '[1/3] Системный этап пропущен пользователем.'
        LogCloseBr       = '[2/3] Закрытие открытых браузеров перед очисткой...'
        LogStopApps      = '[2/3] Завершение фоновых процессов OneDrive / Teams / Edge перед очисткой автозагрузки...'
        LogProfCount     = '[2/3] Найдено профилей для обработки: {0}'
        LogProfClean     = '  -> [{0}] очистка Temp и данных браузеров...'
        LogProfSkip      = '     [SKIP] [{0}] куст реестра занят после 3 попыток или нет доступа'
        LogProfOk        = '     [OK] [{0}]: записано {1}/{2}, [VERIFIED] {3}/{2}, автозагрузок удалено: {4}'
        LogProfWarn      = '     [WARN] [{0}]: записано {1}/{2}, [VERIFIED] {3}/{2}, автозагрузок удалено: {4} | не сошлись: {5}'
        LogProfUserSkip  = '[2/3] Обработка профилей и браузеров пропущена пользователем.'
        LogRecycle       = '[3/3] Очистка Корзины на диске {0}...'
        LogWU            = '[3/3] Остановка служб обновлений (wuauserv, bits, UsoSvc) и очистка SoftwareDistribution...'
        LogWUWait        = '  -> Служба {0}: статус {1}'
        LogDO            = '[3/3] Очистка кэша Delivery Optimization...'
        LogWinSxS        = '[3/3] Запуск DISM StartComponentCleanup (очистка WinSxS)...'
        LogWinSxSDone    = '  [OK] DISM StartComponentCleanup завершён (код: {0}).'
        LogNetPrint      = '[3/3] Сброс DNS-кэша и очистка очереди спулера печати...'
        LogNetPrintDone  = '  [OK] DNS-кэш сброшен, очищено файлов очереди печати: {0}.'
        LogSfcStart      = '[3/3] Запуск DISM RestoreHealth и SFC /scannow...'
        LogDismHealthOk  = '  [OK] DISM RestoreHealth завершён (код: {0}).'
        LogSfcOk         = '  [OK] SFC /scannow завершён (код: {0}).'
        LogSysSkip       = '[3/3] Системная очистка и обслуживание пропущены пользователем.'
        LogDone          = 'Готово! Освобождено места на диске {0} ~{1}'
        LogAuditStart    = '--- АУДИТ ПК (режим только чтения, без внесения изменений) ---'
        LogAuditPol      = '[Аудит] Системные политики HKLM ({0}): активно {1}/{2}'
        LogAuditPolMiss  = '  - Не задано: {0}'
        LogAuditHiberOn  = '[Аудит] Гибернация: включена (hiberfil.sys: {0} ГБ)'
        LogAuditHiberOff = '[Аудит] Гибернация: отключена (hiberfil.sys отсутствует)'
        LogAuditProv     = '[Аудит] Рекламных Provisioned UWP-пакетов в образе: {0}'
        LogAuditProfHead = '[Аудит] Проверка профилей пользователей ({0}):'
        LogAuditProfItem = '  -> [{0}]: деблоат {1}/{2}, визуал {3}/8, лишних автозагрузок: {4}'
        LogAuditProfLock = '  -> [{0}]: куст реестра занят, проверка пропущена'
        LogAuditDisk     = '[Аудит] Кэш Windows Update: {0} МБ | Заданий в спулере печати: {1}'
        LogAuditEnd      = '--- Аудит завершён ---'
        UpdTitle         = 'Доступно обновление'
        UpdHeading       = 'Доступна новая версия AutoDebloaterUI {0}'
        UpdBody          = 'Вы хотите скачать и обновить программу автоматически прямо сейчас?'
        UpdNote          = 'По умолчанию обновляется только AutoDebloaterUI.bat, а config.json и settings.json остаются нетронутыми.'
        UpdVerLabel      = 'Текущая версия: v{0}  →  Новая версия: {1}'
        UpdBtnYes        = 'Да, обновить'
        UpdBtnNo         = 'Нет'
        UpdBadge         = 'Обновить до {0}'
        StUpdDownloading = 'Скачивание и установка обновления {0}...'
        StUpdDone        = 'Обновление {0} установлено! Перезапуск программы...'
        StUpdFailed      = 'Не удалось выполнить автообновление. Подробности в логе.'
        LogUpdAvail      = '[INFO] Доступно обновление на GitHub: {0} (текущая: v{1}).'
        LogUpdStart      = '[UPDATE] Скачивание обновления AutoDebloaterUI {0} с GitHub...'
        LogUpdOk         = '[UPDATE] Файл успешно обновлён ({0}). Перезапуск...'
        LogUpdErr        = '[UPDATE] Не удалось обновить автоматически: {0}'
        UpdErrOpenMsg    = "Не удалось автоматически обновить файл:`n{0}`n`n(Возможно, флешка уже извлечена, нет доступа на запись или пропал интернет.)`n`nОткрыть страницу релиза {1} на GitHub в браузере?"
        ChkRestartExp    = 'Перезапустить Проводник (explorer.exe) для немедленного применения настроек UI'
        TipRestartExp    = "Кратковременно перезапускает процесс explorer.exe после завершения работы, чтобы классическое меню ПКМ Windows 11, скрытие виджетов и настройки визуальных эффектов вступили в силу сразу без перезагрузки ПК.`n`nАвтоматически пропускается, если выбрана перезагрузка или выключение ПК."
        ChkAutoSaveLog   = 'Автосохранение лога в Logs\'
        TipAutoSaveLog   = "Автоматически сохраняет полный отчёт работы (Logs\AutoDebloaterUI_v1.4.1_<ПК>_<Дата>.txt) в папку запуска (например, на флешку) после каждого прогона или аудита."
        PostActLabel     = 'После завершения:'
        PostActNone      = 'Ничего'
        PostActReboot    = 'Перезагрузить'
        PostActShutdown  = 'Выключить'
        TipPostAction    = "Выберите действие после завершения всех этапов:`n• Ничего — оставить ПК включённым;`n• Перезагрузить — запустить 20-секундный таймер перезагрузки;`n• Выключить — запустить 20-секундный таймер выключения.`n`nТаймер можно отменить одной кнопкой в течение 20 секунд."
        LogFilterLabel   = 'Лог:'
        LogFilterAll     = 'Подробный'
        LogFilterCompact = 'Краткий'
        LogFilterSummary = 'Только итоги и ошибки'
        BtnStop          = 'Остановить'
        BtnStopping      = 'Остановка...'
        BtnRunAgain      = 'Запустить снова'
        BtnCacheWinUtil  = 'Кэш WinUtil'
        BtnCachingWU     = 'Загрузка...'
        TipCacheWinUtil  = "Скачивает актуальный скрипт Chris Titus WinUtil (winutil.ps1) в папку запуска рядом с .bat для последующей работы на ПК без интернета."
        BtnRestartExp    = 'Проводник ↻'
        TipBtnRestExp    = "Перезапустить Проводник (explorer.exe) прямо сейчас, чтобы применить изменения интерфейса без перезагрузки ПК."
        BtnSysRestore    = 'Откат ОС'
        TipBtnSysRest    = "Открыть стандартный мастер «Восстановление системы» Windows (rstrui.exe) для отката к ранее созданной точке восстановления."
        BtnOpenFolder    = 'Папка / Logs'
        TipBtnOpenFold   = "Открыть исходную папку запуска (config.json, settings.json, winutil.ps1 и папку Logs) в Проводнике."
        TipVersionCheck  = 'Нажмите, чтобы проверить обновления на GitHub'
        StatTime         = 'Время: {0}'
        TimeMinSec       = '{0} мин {1} сек'
        TimeSec          = '{0} сек'
        BtnCancelReboot  = 'Отменить перезагрузку ({0}с)'
        StDoneReboot     = 'Готово! Перезагрузка ПК через {0} сек...'
        StRebootNow      = 'Перезагрузка компьютера...'
        StRebootCancel   = 'Перезагрузка отменена. Можно сохранить лог или запустить снова.'
        StStopping       = 'Остановка задачи и освобождение ресурсов...'
        StCancelled      = 'Операция остановлена пользователем. Интерфейс разблокирован.'
        StRestartExp     = 'Этап 3/3: Перезапуск Проводника (explorer.exe)...'
        StUpdChecking    = 'Проверка обновлений на GitHub...'
        StUpdLatest      = 'Установлена актуальная версия (v{0}).'
        StUpdCheckErr    = 'Не удалось проверить обновления (нет сети или недоступен GitHub).'
        StCacheWUStart   = 'Скачивание офлайн-копии winutil.ps1 с christitus.com...'
        StCacheWUOk      = 'Офлайн-кэш winutil.ps1 сохранён в папку запуска!'
        StCacheWUErr     = 'Не удалось скачать winutil.ps1: {0}'
        StFolderErr      = 'Исходная папка недоступна (возможно, флешка извлечена).'
        StExpRestarted   = 'Проводник (explorer.exe) успешно перезапущен.'
        StAutoLogSaved   = 'Лог автоматически сохранён в Logs\{0}'
        LogRestartExp    = '[3/3] Перезапуск Проводника (explorer.exe)...'
        LogRestartExpOk  = '  [OK] Проводник перезапущен.'
        LogCancelled     = '[CANCEL] Выполнение прервано пользователем. Открытые ресурсы и кусты реестра освобождены.'
        LogRebootCancel  = 'Перезагрузка ПК отменена пользователем.'
        LogDoneTimed     = 'Готово! Освобождено места на диске {0} ~{1} (Время: {2})'
        LogAutoLogOk     = '[OK] Полный лог автоматически сохранён: {0}'
        LogAutoLogSkip   = '[INFO] Автосохранение лога пропущено (исходная папка недоступна для записи).'
        LogCacheWUOk     = '[OK] Локальный офлайн-кэш winutil.ps1 обновлён: {0}'
        LogCacheWUErr    = '[WARN] Ошибка скачивания офлайн-кэша winutil.ps1: {0}'
        ChkDefaultWall   = 'Сбросить и закрепить стандартные обои Windows и экран блокировки (все профили)'
        TipDefaultWall   = "Возвращает стандартные обои рабочего стола (img0.jpg) и экрана блокировки (img100.jpg) Windows и запрещает их смену для всех локальных, доменных и новых (Default) профилей:`n• очищает кэш старых обоев (TranscodedWallpaper / CachedFiles) в каждом профиле;`n• применяет политики рабочего стола (Policies\System\Wallpaper, NoChangingWallPaper);`n• закрепляет экран блокировки через HKLM Policies\Personalization + PersonalizationCSP и отключает Spotlight.`n`nПо умолчанию снято — удобно для школьных и офисных ПК."
        ChkKeyboard      = 'Настроить языки клавиатуры и раскладку по умолчанию (все профили)'
        TipKeyboard      = "Для всех локальных, доменных и новых (Default) профилей (плюс экран входа):`n• добавляет выбранные языки клавиатуры из выпадающего списка, если их ещё нет;`n• делает выбранный язык раскладкой №1 и методом ввода по умолчанию (Preload, User Profile\Languages, InputMethodOverride);`n• опция «Только выбранные» дополнительно удаляет лишние раскладки, добавленные пользователями.`n`nПо умолчанию снято — отметьте, чтобы открыть выбор языков."
        KbdMultiFmt      = 'Языки: {0} ▾'
        KbdDefaultFmt    = 'По умолчанию: {0} ▾'
        KbdMultiTitle    = 'Выберите один или несколько языков:'
        KbdDefTitle      = 'Язык клавиатуры по умолчанию:'
        KbdPopupDone     = 'Готово'
        ChkKbdReplace    = 'Только выбранные'
        TipKbdReplace    = "Если отмечено — удаляет из профилей все остальные раскладки, оставляя строго выбранный набор (удобно для школьных и общих ПК).`nЕсли снято — просто добавляет выбранные языки и ставит основной первым, сохраняя остальные."
        LogWallSysOk     = '[2/3] Политики стандартного экрана блокировки (HKLM + CSP): записано {0}/{1}, [VERIFIED] {2}/{1}'
        LogWallSysWarn   = '[2/3] [WARN] Политики экрана блокировки: записано {0}/{1}, [VERIFIED] {2}/{1}'
        LogKbdDefOk      = '[2/3] Экран входа (.DEFAULT): раскладка по умолчанию установлена на {0} [{1}].'
        LogProfWallOk    = '     [OK] [{0}] обои Windows сброшены и закреплены ({1}/{2})'
        LogProfWallWarn  = '     [WARN] [{0}] обои Windows: подтверждено {1}/{2}'
        LogProfKbdOk     = '     [OK] [{0}] клавиатура: по умолчанию {1} [{2}] | набор: {3} [VERIFIED]'
        LogProfKbdWarn   = '     [WARN] [{0}] клавиатура: не все параметры подтвердились ({1})'
        TipWarnCount     = 'Количество предупреждений [WARN] в текущем логе (подсвечены жёлтым)'
        TipErrCount      = 'Количество ошибок [ERROR] в текущем логе (подсвечены красным)'
        LogAuditWallKbd  = '[Аудит] Политики экрана блокировки: {0}/8 | Раскладка входа (.DEFAULT): {1}'
        ChkNoOneDrive    = 'Полностью удалить и заблокировать OneDrive (задачи, профили, политика HKLM)'
        TipNoOneDrive    = "Надёжно удаляет клиент OneDrive и блокирует его возврат на всех профилях (не трогая пользовательские файлы C:\Users\*\OneDrive):`n• завершает процессы OneDrive, OneDriveStandaloneUpdater и FileCoAuth;`n• удаляет все задания OneDrive в Планировщике (Startup, Standalone Update, Reporting);`n• запускает штатный деинсталлятор из SysWOW64 / System32 / Program Files;`n• очищает бинарники клиента AppData\Local\Microsoft\OneDrive и автозагрузку Run во всех профилях (включая Default и S-1-5-19/20);`n• закрепляет запрет политикой HKLM (DisableFileSyncNGSC = 1, DisableFileSync = 1) с проверкой [VERIFIED] и скрывает значок в Проводнике.`n`nПо умолчанию снято — включайте на ПК, где OneDrive не используется."
        StOneDrive       = 'Этап 1/3: Удаление и блокировка OneDrive (процессы, задачи, политика HKLM)...'
        LogODStart       = '[1/3] Полное удаление и блокировка OneDrive (файлы пользователей не затрагиваются)...'
        LogODTasks       = '  -> Удалено заданий OneDrive в Планировщике: {0}'
        LogODUninst      = '  -> Выполнен деинсталлятор OneDrive: {0}'
        LogODPolOk       = '  [VERIFIED] Политика запрета OneDrive (HKLM): подтверждено {0}/2, очищено системных Run: {1}.'
        LogODPolWarn     = '  [WARN] Политика запрета OneDrive (HKLM): подтверждено {0}/2, очищено системных Run: {1}.'
        LogODProfSummary = '[2/3] [OK] OneDrive по профилям: удалено установок в AppData: {0}, записей Run: {1}.'
        LogAuditOneDrive = '[Аудит] OneDrive: политика запрета {0}/2 | задач в Планировщике: {1} | установок в профилях: {2}'
        ChkAppCaches     = 'Очистить кэши Microsoft Teams (Classic/New) и Office во всех профилях (учётки сохраняются)'
        TipAppCaches     = "Безопасно очищает файловые кэши Microsoft Teams (Classic и New Teams WebView) и кэш веб-надстроек Microsoft Office (Wef) во всех профилях пользователей.`n`nOfficeFileCache (несинхронизированные документы OneDrive/SharePoint), учётные записи и токены входа НЕ затрагиваются."
        ChkStaleProfiles = 'Удалить неактивные профили пользователей старше 180 дней (белый список защищён)'
        TipStaleProfiles = "Удаляет с компьютера давно неиспользуемые профили (старше 180 дней по реальной дате последнего входа в Windows ProfileList) через штатный механизм Win32_UserProfile.Delete().`n`nЖёсткий белый список (НИКОГДА не удаляются): встроенный администратор (RID 500), все участники локальной группы «Администраторы» (S-1-5-32-544), Administrator/Admin/Default/Public, текущий пользователь, все загруженные сессии и имена из необязательного exclude_profiles.txt.`n`nПо умолчанию снято и НЕ входит в пресеты — включайте осознанно на общих школьных ПК."
        ChkBrowserNoPass = 'Запретить сохранение паролей и карт в Chrome и Edge (политики HKLM)'
        TipBrowserNoPass = "Прописывает официальные политики HKLM для Google Chrome и Microsoft Edge с контрольной проверкой [VERIFIED]:`n• PasswordManagerEnabled = 0 (отключает предложение сохранять пароли);`n• AutofillCreditCardEnabled = 0 (отключает автозаполнение банковских карт).`n`nПо умолчанию снято — идеально для общих школьных и офисных компьютеров."
        ChkClassPower    = 'Настроить электропитание для уроков и проекторов (от сети: без сна, экран 60 мин, USB)'
        TipClassPower    = "Настраивает активную схему питания Windows для работы от сети (AC) через powercfg:`n• отключает переход в сон от сети (standby-timeout-ac 0);`n• увеличивает таймаут отключения экрана до 60 минут (monitor-timeout-ac 60);`n• отключает выборочное отключение питания USB, чтобы не отваливались интерактивные доски и принтеры.`n`nНастройки от батареи (DC) не изменяются. По умолчанию снято."
        ChkDomainSync    = 'Синхронизировать время и обновить доменные политики (w32tm + gpupdate)'
        TipDomainSync    = "Выполняет профилактику доменного ПК с жёсткими таймаутами (не зависает без сети):`n• при необходимости запускает службу времени Windows (w32time) и выполняет w32tm /resync /force;`n• обновляет групповые политики домена (gpupdate /force, таймаут 45 сек).`n`nПо умолчанию снято — полезно для школьных ПК после каникул и простоя."
        ChkInventoryCsv  = 'Сводка в Inventory.csv'
        TipInventoryCsv  = "После каждого аудита или прогона безопасно (с блокировкой файла для сетевых папок) дописывает одну строку с характеристиками ПК (CPU, ОЗУ, модель и SMART диска, ОС, свободно до/после, статус политик/OneDrive, WARN/ERR) в Logs\Inventory.csv.`n`nГотово к открытию в Excel и Google Таблицах."
        UpdChkConfig     = 'Обновить также config.json до рекомендованного (заменит текущий файл)'
        LogUpdCfgOk      = '[UPDATE] Файл config.json также обновлён до версии {0}.'
        LogWinCfgFilter  = '  [INFO] Из временной копии config.json исключён WPFTweaksRemoveOneDrive (используется встроенный модуль OneDrive).'
        StBrowserNoPass  = 'Этап 1/3: Применение политик запрета сохранения паролей (Chrome / Edge)...'
        StClassPower     = 'Этап 1/3: Настройка электропитания для уроков и проекторов...'
        StDomainSync     = 'Этап 3/3: Синхронизация времени и обновление политик (w32tm + gpupdate)...'
        StStaleClean     = 'Этап 2/3: Поиск и удаление неактивных профилей (>180 дней)...'
        LogNoPassOk      = '[1/3] [VERIFIED] Запрет паролей/карт Chrome & Edge (HKLM): подтверждено {0}/4.'
        LogNoPassWarn    = '[1/3] [WARN] Запрет паролей/карт Chrome & Edge (HKLM): подтверждено {0}/4.'
        LogClassPowerOk  = '[1/3] [OK] Электропитание для уроков настроено (AC: без сна, экран 60 мин, USB без отключения).'
        LogStaleStart    = '[2/3] Проверка неактивных профилей пользователей (старше 180 дней)...'
        LogStaleDel      = '  -> Удалён неактивный профиль [{0}] (последний вход: {1}, ~{2} МБ)'
        LogStaleSkip     = '  [WARN] Не удалось удалить профиль [{0}]: {1}'
        LogStaleDone     = '  [OK] Удалено неактивных профилей (>180 дн.): {0} (освобождено ~{1} ГБ).'
        LogAppCacheDone  = '[2/3] [OK] Очистка кэшей Microsoft Teams / Office завершена (обработано каталогов: {0}).'
        LogDumpsClean    = '[3/3] Очистка Windows\Temp, дампов сбоев (Minidump/MEMORY.DMP/CrashDumps) и отчётов WER...'
        LogDomainSync    = '[3/3] Синхронизация времени (w32tm) и обновление групповых политик (gpupdate /force)...'
        LogDomainSyncOk  = '  [OK] Синхронизация домена завершена (w32tm код: {0}, gpupdate код: {1}).'
        LogDomainSyncWrn = '  [WARN] Синхронизация домена завершилась с кодами: w32tm={0}, gpupdate={1} (возможно, нет связи с контроллером).'
        LogAuditHw       = '[Аудит] Железо: {0} | ОЗУ: {1} ГБ | Диск: {2} [{3}]'
        LogAuditNoPass   = '[Аудит] Запрет паролей в браузерах (Chrome/Edge): {0}/4'
        LogAuditStale    = '[Аудит] Неактивные профили (>180 дн.): {0} (~{1} ГБ)'
        LogInvSaved      = '[OK] Сводка ПК добавлена в таблицу: {0}'
        LogInvSkip       = '[INFO] Запись в Inventory.csv пропущена (исходная папка недоступна для записи).'
        LogWinSilentStd  = '[1/3] Тихий режим без config.json: запуск WinUtil с пресетом -Preset Standard...'
        LogWinDoneOk     = '  [OK] WinUtil завершил работу без ошибок (код: 0).'
        LogWinDoneWarn   = '  [WARN] WinUtil завершился с кодом возврата: {0}.'
        LogDismHealthErr = '  [ERROR] DISM RestoreHealth завершился с ошибкой (код: {0}).'
        LogSfcErr        = '  [ERROR] SFC /scannow завершился с ошибкой (код: {0}).'
        LogWinSxSErr     = '  [ERROR] DISM StartComponentCleanup завершился с ошибкой (код: {0}).'
        LogHiveUnloadErr = '  [ERROR] Не удалось выгрузить куст реестра HKU\{0} (профиль может остаться заблокированным).'
        ConfirmRunTitle  = 'Подтверждение запуска'
        ConfirmRunApps   = 'Сейчас запущены следующие приложения, они будут принудительно закрыты: {0}'
        ConfirmRunStale  = 'Включено удаление неактивных профилей пользователей (старше {0} дней). Это действие необратимо.'
        ConfirmRunAsk    = 'Продолжить выполнение?'
        ConfirmCloseTitle = 'Выполнение не завершено'
        ConfirmCloseBody  = 'Задача сейчас выполняется. Принудительно остановить работу и закрыть окно?'
    }
    EN = @{
        Title            = 'AutoDebloaterUI'
        SysInfoFmt       = '{0}  |  {1} (Build {2})  |  Free on {3} {4} GB'
        CfgAuto          = 'WinUtil: Auto (config.json)'
        CfgInter         = 'WinUtil: Interactive'
        CfgLocalTag      = ' + local winutil.ps1'
        BadgeUsb         = 'Running from admin %TEMP% — safe to remove USB'
        BadgeLocal       = 'Standalone mode (admin %TEMP%)'
        BadgeNet         = 'Network launch — running locally from admin %TEMP%'
        Step1Title       = '1. System / WinUtil'
        Step2Title       = '2. Profiles'
        Step3Title       = '3. Cleanup / Maint.'
        Step4Title       = '4. Final Action'
        StateWait        = 'Waiting'
        StateRun         = 'Running...'
        StateDone        = 'Done'
        StateSkip        = 'Skipped'
        StateCancel      = 'Cancelled'
        OptHeader        = 'Execution Options'
        OptHint          = 'Hover (?) for details  •  Click version to check updates  •  CLI: /safe /full /clean /audit /silent'
        PresetSafe       = 'Recommended'
        PresetFull       = 'Full (IT)'
        PresetClean      = 'Cleanup Only'
        BtnSavePreset    = 'Save Selection'
        BtnPresetSaved   = 'Saved!'
        ChkRestore       = 'Create a System Restore Point before making changes'
        ChkWinUtil       = 'Run Chris Titus WinUtil (online + offline winutil.ps1 fallback)'
        ChkPolicies      = 'Lock down HKLM System Policies (ads, Copilot, widgets/feeds, OOBE)'
        ChkProvisioned   = 'Remove consumer UWP bloatware & Copilot app (existing & future profiles)'
        ChkHiber         = 'Disable Hibernation and Fast Startup (powercfg /h off)'
        ChkProfiles      = 'Debloat all user profiles (Win 10/11 aware + read-back verify + startup)'
        ChkVisuals       = 'Simplify UI animations and visual effects (8 tweaks)'
        ChkBrowsers      = 'Clean Temp & browser cache (Chrome, Edge, Brave, Opera, Vivaldi, Yandex, Firefox)'
        ChkHistory       = 'Clear browsing history (keeps saved passwords and bookmarks)'
        ChkSysClean      = 'Empty Recycle Bin, Windows Update, Delivery Optimization, Windows\Temp & crash dumps'
        ChkWinSxS        = 'Clean WinSxS component store (DISM StartComponentCleanup)'
        ChkNetPrint      = 'Flush DNS cache & clear stuck Print Spooler jobs'
        ChkSfcDism       = 'Verify & repair Windows integrity (DISM RestoreHealth + SFC)'
        ChkShutdown      = 'Automatically shut down PC 20 seconds after completion'
        TipRestore       = "Creates a Windows System Restore Point (Checkpoint-Computer) on the system drive before making changes.`n`nIf Windows enforces the 24-hour cooldown, a warning is logged and execution continues safely."
        TipWinUtil       = "Checks connectivity to christitus.com (TLS 1.2) and runs the official Chris Titus WinUtil (automatically falls back to a local winutil.ps1 when offline).`n`nIn auto mode (with config.json — 19 tweaks), it runs in the background:`n• Telemetry & Privacy: disables Windows telemetry & scheduled collectors, Activity History, Location tracking, and UEFI/BIOS bloatware injection (WPBT);`n• Services, RAM & Disk: switches dozens of non-essential services to Manual, consolidates svchost.exe processes, disables P2P Delivery Optimization, disables Search Indexing (WSearch), and cleans system Temp files;`n• Shell & UI: removes Bing & Store web search from Start, disables Explorer folder auto-discovery, disables Widgets/Feeds, optimizes display effects (Win 11: classic context menu & End Task on taskbar);`n• Apps & Edge: blocks consumer app auto-installs, disables background UWP apps, and strips telemetry, ads, and shopping assistant inside Edge.`n`nIf config.json is not present, opens the interactive WinUtil window."
        TipPolicies      = "Writes machine-wide policies under HKLM\SOFTWARE\Policies and verifies each with read-back [VERIFIED]:`n• blocks consumer app auto-installs and tips (CloudContent);`n• disables Copilot (WindowsCopilot);`n• disables Widgets on Windows 11 or News & Interests on Windows 10;`n• disables Chromium Edge Startup Boost, Background Mode, and Sidebar (4 active policies, WebView2 untouched);`n• blocks the post-update 'Let's finish setting up your device' OOBE screen.`n`nPolicies apply to all current and future users and survive Windows Updates."
        TipProvisioned   = "Removes consumer UWP packages from the OS image (Remove-AppxProvisionedPackage) and for all existing users (Remove-AppxPackage -AllUsers): Microsoft.Copilot, Microsoft.BingSearch, Clipchamp, Bing News/Weather, Solitaire, GetStarted, Office Hub, People, To Do, Feedback Hub, Zune Video, consumer Teams.`n`nStore, Xbox, Calculator, Snipping Tool, and Photos are untouched."
        TipHiber         = "Runs powercfg /h off to disable Hibernation and Fast Startup, deleting hiberfil.sys (typically frees 3–12 GB).`n`nUnchecked by default to preserve hibernation on personal laptops."
        TipProfiles      = "Processes all user profiles (including Default, skipping system/temp profiles like defaultuser0/TEMP/.bak) with 3 reg-load retries and read-back verification [VERIFIED]:`n• disables background apps, Advertising ID, 9 ContentDeliveryManager flags, and OOBE prompt;`n• on Windows 11: hides Widgets, Copilot button, and restores classic right-click menu;`n• stops running OneDrive/Teams/Edge processes and removes their startup entries."
        TipVisuals       = "Disables extra window/taskbar animations, icon shadows, Aero Peek, lowers menu delay, and disables showing window contents while dragging (DragFullWindows = 0).`n`nUnchecked by default — ideal for older or office PCs."
        TipBrowsers      = "Closes supported browsers and clears AppData\Local\Temp plus caches across all profiles for Chrome, Edge, Brave, Opera / Opera GX, Vivaldi, Yandex Browser, and Firefox.`n`nPasswords, bookmarks, history, cookies, and extensions are NOT deleted."
        TipHistory       = "Deletes browsing history files in Chromium-based browsers (Chrome, Edge, Brave, Opera, Vivaldi, Yandex) across all profiles.`n`nPasswords, bookmarks, and cookies remain intact. Firefox history is skipped to protect bookmarks in places.sqlite."
        TipSysClean      = "Performs safe system drive cleanup (personal files are never touched):`n• empties the Recycle Bin for all users;`n• stops wuauserv, bits, and UsoSvc non-blockingly (up to 15s without hangs), clears SoftwareDistribution\Download, and restarts services;`n• clears the Delivery Optimization cache;`n• removes system temp & crash data: Windows\Temp, Minidump, MEMORY.DMP, WER reports, and per-profile CrashDumps."
        TipWinSxS        = "Runs DISM /Online /Cleanup-Image /StartComponentCleanup to remove superseded OS component versions in WinSxS.`n`nOften frees 2–10 GB on established PCs, but takes 3–10 minutes, so it is unchecked by default."
        TipNetPrint      = "Network & print maintenance:`n• flushes the DNS resolver cache (ipconfig /flushdns);`n• stops Print Spooler, clears stuck jobs in System32\spool\PRINTERS, and restarts Spooler."
        TipSfcDism       = "Runs full Windows system integrity check and repair:`n• DISM /Online /Cleanup-Image /RestoreHealth;`n• sfc /scannow.`n`nCan take 10–25 minutes — recommended for sluggish or malfunctioning machines."
        TipShutdown      = "Starts a 20-second shutdown countdown after completion so policies and registry tweaks take full effect. Can be cancelled with one click."
        StatProfiles     = 'Profiles: {0}'
        StatFreed        = 'Freed: {0}'
        UnitMB           = 'MB'
        UnitGB           = 'GB'
        BtnStart         = 'Start'
        BtnAudit         = 'PC Audit'
        BtnAuditing      = 'Auditing...'
        BtnRunning       = 'Running...'
        BtnFinished      = 'Finished'
        BtnCopyLog       = 'Copy Log'
        BtnCopied        = 'Copied!'
        BtnSaveLog       = 'Save Log'
        BtnClose         = 'Close'
        BtnCancelShut    = 'Cancel Shutdown ({0}s)'
        StReady          = 'Ready. Pick a preset or options and click "Start" (or run "PC Audit").'
        StLoadedSettings = 'Loaded custom selection from settings.json. Click "Start" or adjust options.'
        StSettingsSaved  = 'Current selection saved to settings.json next to the script.'
        StSettingsErr    = 'Could not save settings.json (source folder unavailable or read-only).'
        StNoOpt          = 'No options selected. Check at least one task and click "Start".'
        StAuditRun       = 'PC Audit (read-only): inspecting policies, profiles, and disk...'
        StAuditDone      = 'Audit complete (no changes were made). Review the report or click "Start".'
        StAuditErr       = 'Audit finished with an error — check the log for details.'
        StRestore        = 'Stage 1/3: Creating System Restore Point...'
        StStep1          = 'Stage 1/3: Running Chris Titus WinUtil...'
        StPolicies       = 'Stage 1/3: Applying & verifying HKLM System Policies...'
        StProvisioned    = 'Stage 1/3: Removing consumer Provisioned UWP packages...'
        StHiber          = 'Stage 1/3: Disabling Hibernation (powercfg /h off)...'
        StStep2Scan      = 'Stage 2/3: Scanning user profiles...'
        StStep2Prof      = 'Stage 2/3: Profile [{0}] ({1} of {2})...'
        StStep3          = 'Stage 3/3: System disk cleanup (Recycle Bin, Windows Update)...'
        StWinSxS         = 'Stage 3/3: Cleaning WinSxS (DISM StartComponentCleanup)...'
        StNetPrint       = 'Stage 3/3: Flushing DNS cache & Print Spooler...'
        StSfcDism        = 'Stage 3/3: Repairing Windows integrity (DISM RestoreHealth + SFC)...'
        StDoneShut       = 'Done! Shutting down PC in {0}s...'
        StDoneStay       = 'All selected tasks completed successfully!'
        StShutNow        = 'Shutting down PC...'
        StShutCancel     = 'Shutdown cancelled. You can save the log or close the window.'
        StLogSaved       = 'Log saved: {0}'
        LogHeader        = '=== AutoDebloaterUI v{0} | {1} | {2} (Build {3}) | Free on {4} {5} GB ==='
        LogShutCancel    = 'PC shutdown cancelled by user.'
        LogRestoreStart  = '[1/3] Creating Windows System Restore Point...'
        LogRestoreOk     = '  [OK] System Restore Point created successfully.'
        LogRestoreWarn   = '  [WARN] Could not create Restore Point: {0}'
        LogWinCheckNet   = '[1/3] Checking connection to christitus.com (TLS 1.2)...'
        LogWinNoNet      = '  [WARN] Cannot reach christitus.com and no local winutil.ps1 found. Skipping WinUtil.'
        LogWinOffline    = '  [INFO] Cannot reach christitus.com — running local winutil.ps1 fallback...'
        LogWinAuto       = '[1/3] Starting WinUtil in auto mode with config.json...'
        LogWinInter      = '[1/3] config.json not found — starting WinUtil in interactive mode...'
        LogPolStart      = '[1/3] Locking down HKLM System Policies ({0})...'
        LogPolOk         = '  [VERIFIED] HKLM Policies: written {0}/{1}, verified {2}/{1}.'
        LogPolWarn       = '  [WARN] HKLM Policies: written {0}/{1}, verified {2}/{1}.'
        LogProvStart     = '[1/3] Scanning & removing consumer Provisioned UWP packages...'
        LogProvRem       = '  -> Removed Provisioned package: {0}'
        LogProvDone      = '  [OK] UWP packages removed: Provisioned={0}, existing users={1}'
        LogHiber         = '[1/3] Disabling Hibernation and Fast Startup (powercfg /h off)...'
        LogStep1Skip     = '[1/3] System stage skipped by user.'
        LogCloseBr       = '[2/3] Closing open browsers before cleanup...'
        LogStopApps      = '[2/3] Stopping background OneDrive / Teams / Edge before startup cleanup...'
        LogProfCount     = '[2/3] Profiles found: {0}'
        LogProfClean     = '  -> [{0}] cleaning Temp and browser data...'
        LogProfSkip      = '     [SKIP] [{0}] registry hive locked after 3 retries or access denied'
        LogProfOk        = '     [OK] [{0}]: written {1}/{2}, [VERIFIED] {3}/{2}, startup removed: {4}'
        LogProfWarn      = '     [WARN] [{0}]: written {1}/{2}, [VERIFIED] {3}/{2}, startup removed: {4} | failed: {5}'
        LogProfUserSkip  = '[2/3] Profile & browser processing skipped by user.'
        LogRecycle       = '[3/3] Emptying Recycle Bin on drive {0}...'
        LogWU            = '[3/3] Stopping update services (wuauserv, bits, UsoSvc) & cleaning SoftwareDistribution...'
        LogWUWait        = '  -> Service {0}: status {1}'
        LogDO            = '[3/3] Cleaning Delivery Optimization cache...'
        LogWinSxS        = '[3/3] Running DISM StartComponentCleanup (WinSxS cleanup)...'
        LogWinSxSDone    = '  [OK] DISM StartComponentCleanup finished (exit code: {0}).'
        LogNetPrint      = '[3/3] Flushing DNS cache & clearing Print Spooler queue...'
        LogNetPrintDone  = '  [OK] DNS flushed, print queue files removed: {0}.'
        LogSfcStart      = '[3/3] Running DISM RestoreHealth & SFC /scannow...'
        LogDismHealthOk  = '  [OK] DISM RestoreHealth finished (exit code: {0}).'
        LogSfcOk         = '  [OK] SFC /scannow finished (exit code: {0}).'
        LogSysSkip       = '[3/3] System cleanup & maintenance skipped by user.'
        LogDone          = 'Done! Space freed on drive {0} ~{1}'
        LogAuditStart    = '--- PC AUDIT (read-only mode, no changes will be made) ---'
        LogAuditPol      = '[Audit] HKLM System Policies ({0}): active {1}/{2}'
        LogAuditPolMiss  = '  - Missing: {0}'
        LogAuditHiberOn  = '[Audit] Hibernation: enabled (hiberfil.sys: {0} GB)'
        LogAuditHiberOff = '[Audit] Hibernation: disabled (hiberfil.sys not present)'
        LogAuditProv     = '[Audit] Consumer Provisioned UWP packages in image: {0}'
        LogAuditProfHead = '[Audit] Inspecting user profiles ({0}):'
        LogAuditProfItem = '  -> [{0}]: debloat {1}/{2}, visuals {3}/8, unwanted startup items: {4}'
        LogAuditProfLock = '  -> [{0}]: registry hive locked, skipped'
        LogAuditDisk     = '[Audit] Windows Update cache: {0} MB | Stuck print spooler files: {1}'
        LogAuditEnd      = '--- Audit complete ---'
        UpdTitle         = 'Update Available'
        UpdHeading       = 'AutoDebloaterUI {0} is available'
        UpdBody          = 'Would you like to download and update the application automatically now?'
        UpdNote          = 'By default, only AutoDebloaterUI.bat is replaced while config.json and settings.json remain untouched.'
        UpdVerLabel      = 'Current version: v{0}  →  New version: {1}'
        UpdBtnYes        = 'Yes, Update'
        UpdBtnNo         = 'No'
        UpdBadge         = 'Update to {0}'
        StUpdDownloading = 'Downloading and installing update {0}...'
        StUpdDone        = 'Update {0} installed! Restarting application...'
        StUpdFailed      = 'Auto-update failed. See log for details.'
        LogUpdAvail      = '[INFO] Update available on GitHub: {0} (current: v{1}).'
        LogUpdStart      = '[UPDATE] Downloading AutoDebloaterUI {0} from GitHub...'
        LogUpdOk         = '[UPDATE] File updated successfully ({0}). Restarting...'
        LogUpdErr        = '[UPDATE] Automatic update failed: {0}'
        UpdErrOpenMsg    = "Could not update the file automatically:`n{0}`n`n(The USB drive may have been removed, folder may be read-only, or connection dropped.)`n`nOpen the {1} release page on GitHub in your browser?"
        ChkRestartExp    = 'Restart Windows Explorer (explorer.exe) to apply UI tweaks immediately'
        TipRestartExp    = "Briefly restarts explorer.exe after completion so Windows 11 classic context menu, hidden Widgets, and visual tweaks take effect immediately without rebooting.`n`nAutomatically skipped if Reboot or Shutdown is selected."
        ChkAutoSaveLog   = 'Auto-save log to Logs\'
        TipAutoSaveLog   = "Automatically saves the full log (Logs\AutoDebloaterUI_v1.4.1_<PC>_<Date>.txt) to the launch folder (e.g. USB drive) after every run or audit."
        PostActLabel     = 'After completion:'
        PostActNone      = 'None'
        PostActReboot    = 'Reboot'
        PostActShutdown  = 'Shutdown'
        TipPostAction    = "Choose what happens after all stages complete:`n• None — keep the PC running;`n• Reboot — start a 20-second reboot countdown;`n• Shutdown — start a 20-second shutdown countdown.`n`nYou can cancel the countdown with one click within 20 seconds."
        LogFilterLabel   = 'Log:'
        LogFilterAll     = 'Detailed'
        LogFilterCompact = 'Compact'
        LogFilterSummary = 'Summary & Errors'
        BtnStop          = 'Stop'
        BtnStopping      = 'Stopping...'
        BtnRunAgain      = 'Run Again'
        BtnCacheWinUtil  = 'WinUtil Cache'
        BtnCachingWU     = 'Downloading...'
        TipCacheWinUtil  = "Downloads the latest Chris Titus WinUtil script (winutil.ps1) next to the .bat file for offline use on PCs without internet."
        BtnRestartExp    = 'Explorer ↻'
        TipBtnRestExp    = "Restart Windows Explorer (explorer.exe) right now to apply UI changes without rebooting."
        BtnSysRestore    = 'System Restore'
        TipBtnSysRest    = "Launch the built-in Windows System Restore wizard (rstrui.exe) to roll back to a previous restore point."
        BtnOpenFolder    = 'Folder / Logs'
        TipBtnOpenFold   = "Open the launch directory (config.json, settings.json, winutil.ps1, and Logs folder) in Explorer."
        TipVersionCheck  = 'Click to check for updates on GitHub'
        StatTime         = 'Time: {0}'
        TimeMinSec       = '{0}m {1}s'
        TimeSec          = '{0}s'
        BtnCancelReboot  = 'Cancel Reboot ({0}s)'
        StDoneReboot     = 'Done! Rebooting PC in {0}s...'
        StRebootNow      = 'Rebooting PC...'
        StRebootCancel   = 'Reboot cancelled. You can save the log or run again.'
        StStopping       = 'Stopping task and releasing resources...'
        StCancelled      = 'Operation stopped by user. Controls unlocked.'
        StRestartExp     = 'Stage 3/3: Restarting Windows Explorer (explorer.exe)...'
        StUpdChecking    = 'Checking GitHub for updates...'
        StUpdLatest      = 'You are on the latest version (v{0}).'
        StUpdCheckErr    = 'Could not check for updates (offline or GitHub unreachable).'
        StCacheWUStart   = 'Downloading offline winutil.ps1 from christitus.com...'
        StCacheWUOk      = 'Offline winutil.ps1 saved to launch folder!'
        StCacheWUErr     = 'Failed to download winutil.ps1: {0}'
        StFolderErr      = 'Launch folder unavailable (USB drive may have been removed).'
        StExpRestarted   = 'Windows Explorer (explorer.exe) restarted successfully.'
        StAutoLogSaved   = 'Log auto-saved to Logs\{0}'
        LogRestartExp    = '[3/3] Restarting Windows Explorer (explorer.exe)...'
        LogRestartExpOk  = '  [OK] Windows Explorer restarted.'
        LogCancelled     = '[CANCEL] Operation aborted by user. Open resources and registry hives cleaned up.'
        LogRebootCancel  = 'PC reboot cancelled by user.'
        LogDoneTimed     = 'Done! Space freed on drive {0} ~{1} (Time: {2})'
        LogAutoLogOk     = '[OK] Full log auto-saved: {0}'
        LogAutoLogSkip   = '[INFO] Auto-save log skipped (launch folder not writable).'
        LogCacheWUOk     = '[OK] Offline winutil.ps1 cache updated: {0}'
        LogCacheWUErr    = '[WARN] Failed to download offline winutil.ps1: {0}'
        ChkDefaultWall   = 'Reset & lock default Windows desktop and lock screen wallpapers (all profiles)'
        TipDefaultWall   = "Resets Desktop (img0.jpg) and Lock Screen (img100.jpg) wallpapers to Windows defaults and locks them against changes across all local, domain, and Default profiles:`n• clears cached user wallpapers (TranscodedWallpaper / CachedFiles);`n• sets per-user wallpaper policies (Policies\System\Wallpaper, NoChangingWallPaper);`n• locks Lock Screen via HKLM Policies\Personalization + PersonalizationCSP and disables Spotlight.`n`nUnchecked by default — ideal for school and shared workstations."
        ChkKeyboard      = 'Configure keyboard languages & default layout (all profiles)'
        TipKeyboard      = "Across all local, domain, and Default profiles (plus Welcome screen):`n• adds the selected keyboard layouts from the dropdown if not already installed;`n• promotes the chosen default layout to #1 and sets InputMethodOverride (Preload, User Profile\Languages);`n• optional 'Selected only' mode removes any other unselected layouts added by users.`n`nUnchecked by default — check to open the language selector."
        KbdMultiFmt      = 'Languages: {0} ▾'
        KbdDefaultFmt    = 'Default: {0} ▾'
        KbdMultiTitle    = 'Select one or more keyboard layouts:'
        KbdDefTitle      = 'Default keyboard layout:'
        KbdPopupDone     = 'Done'
        ChkKbdReplace    = 'Selected only'
        TipKbdReplace    = "When checked, removes any other layouts from profiles and keeps strictly the selected set (ideal for school & shared PCs).`nWhen unchecked, adds the selected layouts and sets the default #1 while preserving other existing languages."
        LogWallSysOk     = '[2/3] Default Lock Screen policies (HKLM + CSP): written {0}/{1}, [VERIFIED] {2}/{1}'
        LogWallSysWarn   = '[2/3] [WARN] Default Lock Screen policies: written {0}/{1}, [VERIFIED] {2}/{1}'
        LogKbdDefOk      = '[2/3] Welcome screen (.DEFAULT): default keyboard set to {0} [{1}].'
        LogProfWallOk    = '     [OK] [{0}] default Windows wallpaper reset & locked ({1}/{2})'
        LogProfWallWarn  = '     [WARN] [{0}] default Windows wallpaper: verified {1}/{2}'
        LogProfKbdOk     = '     [OK] [{0}] keyboard: default {1} [{2}] | set: {3} [VERIFIED]'
        LogProfKbdWarn   = '     [WARN] [{0}] keyboard: partial verification ({1})'
        TipWarnCount     = 'Number of [WARN] warnings in the current log (highlighted in yellow)'
        TipErrCount      = 'Number of [ERROR] errors in the current log (highlighted in red)'
        LogAuditWallKbd  = '[Audit] Lock Screen policies: {0}/8 | Welcome keyboard (.DEFAULT): {1}'
        ChkNoOneDrive    = 'Completely remove & block OneDrive (tasks, all profiles, HKLM policy)'
        TipNoOneDrive    = "Reliably removes the OneDrive client and prevents it from returning across all profiles (never touches user files in C:\Users\*\OneDrive):`n• stops OneDrive, OneDriveStandaloneUpdater, and FileCoAuth processes;`n• removes all OneDrive Scheduled Tasks (Startup, Standalone Update, Reporting);`n• runs the official uninstaller from SysWOW64 / System32 / Program Files;`n• cleans per-user client binaries (AppData\Local\Microsoft\OneDrive) and Run startup entries across all profiles (including Default and S-1-5-19/20);`n• locks down HKLM Policy (DisableFileSyncNGSC = 1, DisableFileSync = 1) with [VERIFIED] check and hides the Explorer sidebar icon.`n`nUnchecked by default — enable on PCs where OneDrive is not needed."
        StOneDrive       = 'Stage 1/3: Removing & blocking OneDrive (processes, tasks, HKLM policy)...'
        LogODStart       = '[1/3] Removing & blocking OneDrive (user data folders are preserved)...'
        LogODTasks       = '  -> OneDrive Scheduled Tasks removed: {0}'
        LogODUninst      = '  -> Ran OneDrive uninstaller: {0}'
        LogODPolOk       = '  [VERIFIED] OneDrive block policy (HKLM): verified {0}/2, system Run entries removed: {1}.'
        LogODPolWarn     = '  [WARN] OneDrive block policy (HKLM): verified {0}/2, system Run entries removed: {1}.'
        LogODProfSummary = '[2/3] [OK] OneDrive across profiles: AppData installs cleaned: {0}, Run entries removed: {1}.'
        LogAuditOneDrive = '[Audit] OneDrive: block policy {0}/2 | Scheduled Tasks: {1} | per-profile installs: {2}'
        ChkAppCaches     = 'Clean Microsoft Teams (Classic/New) & Office caches across all profiles (keeps logins)'
        TipAppCaches     = "Safely clears file caches for Microsoft Teams (Classic and New Teams WebView) and Microsoft Office web add-in cache (Wef) across all user profiles.`n`nOfficeFileCache (pending OneDrive/SharePoint edits), user accounts, and sign-in tokens are NEVER touched."
        ChkStaleProfiles = 'Delete inactive user profiles older than 180 days (protected whitelist)'
        TipStaleProfiles = "Deletes long-unused local/domain profiles (older than 180 days based on actual Windows ProfileList logon timestamp) via the official Win32_UserProfile.Delete() API.`n`nHardcoded whitelist (NEVER deleted): built-in Administrator (RID 500), all members of local Administrators (S-1-5-32-544), Administrator/Admin/Default/Public, current user, any loaded session, plus names in an optional exclude_profiles.txt.`n`nUnchecked by default and excluded from all presets — opt-in only for shared/school PCs."
        ChkBrowserNoPass = 'Block password saving & credit card autofill in Chrome & Edge (HKLM policies)'
        TipBrowserNoPass = "Writes official HKLM policies for Google Chrome and Microsoft Edge with [VERIFIED] read-back:`n• PasswordManagerEnabled = 0 (disables password save prompts);`n• AutofillCreditCardEnabled = 0 (disables payment card autofill).`n`nUnchecked by default — ideal for shared school and office computers."
        ChkClassPower    = 'Configure classroom & projector power plan (AC: never sleep, display 60m, USB)'
        TipClassPower    = "Configures the active Windows power plan for mains power (AC) via powercfg:`n• disables AC sleep (standby-timeout-ac 0);`n• sets AC display timeout to 60 minutes (monitor-timeout-ac 60);`n• disables USB Selective Suspend on AC so smartboards and USB printers stay connected.`n`nBattery (DC) settings are left unchanged. Unchecked by default."
        ChkDomainSync    = 'Sync system time & refresh domain Group Policy (w32tm + gpupdate)'
        TipDomainSync    = "Performs domain PC refresh with strict timeouts (never hangs when offline):`n• starts Windows Time (w32time) if needed and runs w32tm /resync /force;`n• refreshes Group Policy (gpupdate /force, 45s timeout).`n`nUnchecked by default — useful for school PCs returning from breaks."
        ChkInventoryCsv  = 'Append Inventory.csv'
        TipInventoryCsv  = "After every audit or run, safely appends one summary row (CPU, RAM, Disk model & SMART health, OS, Free space before/after, Policy/OneDrive status, WARN/ERR) to Logs\Inventory.csv using exclusive file locking for multi-PC network shares.`n`nReady to open in Excel and Google Sheets."
        UpdChkConfig     = 'Also update config.json to the recommended version (replaces current file)'
        LogUpdCfgOk      = '[UPDATE] config.json was also updated to {0}.'
        LogWinCfgFilter  = '  [INFO] Filtered WPFTweaksRemoveOneDrive from temporary config.json (handled by built-in OneDrive module).'
        StBrowserNoPass  = 'Stage 1/3: Applying browser password-block policies (Chrome / Edge)...'
        StClassPower     = 'Stage 1/3: Configuring classroom & projector power plan...'
        StDomainSync     = 'Stage 3/3: Syncing system time & refreshing Group Policy (w32tm + gpupdate)...'
        StStaleClean     = 'Stage 2/3: Scanning & removing inactive profiles (>180 days)...'
        LogNoPassOk      = '[1/3] [VERIFIED] Chrome & Edge password/card block policies (HKLM): verified {0}/4.'
        LogNoPassWarn    = '[1/3] [WARN] Chrome & Edge password/card block policies (HKLM): verified {0}/4.'
        LogClassPowerOk  = '[1/3] [OK] Classroom power settings applied (AC: never sleep, display 60m, USB always on).'
        LogStaleStart    = '[2/3] Scanning inactive user profiles (older than 180 days)...'
        LogStaleDel      = '  -> Deleted inactive profile [{0}] (last logon: {1}, ~{2} MB)'
        LogStaleSkip     = '  [WARN] Could not delete profile [{0}]: {1}'
        LogStaleDone     = '  [OK] Inactive profiles (>180d) deleted: {0} (freed ~{1} GB).'
        LogAppCacheDone  = '[2/3] [OK] Microsoft Teams / Office cache cleanup finished (folders cleaned: {0}).'
        LogDumpsClean    = '[3/3] Cleaning Windows\Temp, crash dumps (Minidump/MEMORY.DMP/CrashDumps) & WER reports...'
        LogDomainSync    = '[3/3] Syncing Windows Time (w32tm) & refreshing Group Policy (gpupdate /force)...'
        LogDomainSyncOk  = '  [OK] Domain sync completed (w32tm exit: {0}, gpupdate exit: {1}).'
        LogDomainSyncWrn = '  [WARN] Domain sync finished with codes: w32tm={0}, gpupdate={1} (DC may be unreachable).'
        LogAuditHw       = '[Audit] Hardware: {0} | RAM: {1} GB | Disk: {2} [{3}]'
        LogAuditNoPass   = '[Audit] Browser password-block policies (Chrome/Edge): {0}/4'
        LogAuditStale    = '[Audit] Inactive profiles (>180 days): {0} (~{1} GB)'
        LogInvSaved      = '[OK] PC summary appended to inventory: {0}'
        LogInvSkip       = '[INFO] Inventory.csv write skipped (launch folder not writable).'
        LogWinSilentStd  = '[1/3] Silent mode without config.json: running WinUtil with -Preset Standard...'
        LogWinDoneOk     = '  [OK] WinUtil finished cleanly (exit code: 0).'
        LogWinDoneWarn   = '  [WARN] WinUtil finished with non-zero exit code: {0}.'
        LogDismHealthErr = '  [ERROR] DISM RestoreHealth failed (exit code: {0}).'
        LogSfcErr        = '  [ERROR] SFC /scannow failed (exit code: {0}).'
        LogWinSxSErr     = '  [ERROR] DISM StartComponentCleanup failed (exit code: {0}).'
        LogHiveUnloadErr = '  [ERROR] Failed to unload registry hive HKU\{0} (profile may remain locked).'
        ConfirmRunTitle  = 'Confirm Start'
        ConfirmRunApps   = 'The following apps are currently running and will be force-closed: {0}'
        ConfirmRunStale  = 'Deletion of inactive user profiles (older than {0} days) is enabled. This cannot be undone.'
        ConfirmRunAsk    = 'Continue?'
        ConfirmCloseTitle = 'Job In Progress'
        ConfirmCloseBody  = 'A job is currently running. Stop it and close the window?'
    }
}

# Win32-обёртка для защиты от сна (SetThreadExecutionState) и мигания панели задач (FlashWindowEx)
try {
    if (-not ('AutoDebloaterNative' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class AutoDebloaterNative {
    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    public static extern uint SetThreadExecutionState(uint esFlags);

    [StructLayout(LayoutKind.Sequential)]
    public struct FLASHWINFO {
        public uint cbSize;
        public IntPtr hwnd;
        public uint dwFlags;
        public uint uCount;
        public uint dwTimeout;
    }

    [DllImport("user32.dll")]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool FlashWindowEx(ref FLASHWINFO pwfi);

    public static void FlashTaskbar(IntPtr hwnd) {
        if (hwnd == IntPtr.Zero) return;
        FLASHWINFO fw = new FLASHWINFO();
        fw.cbSize = (uint)Marshal.SizeOf(fw);
        fw.hwnd = hwnd;
        fw.dwFlags = 3 | 12; // FLASHW_ALL | FLASHW_TIMERNOFG
        fw.uCount = 5;
        fw.dwTimeout = 0;
        FlashWindowEx(ref fw);
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool SystemParametersInfoW(uint uiAction, uint uiParam, string pvParam, uint fWinIni);

    public static void SetWallpaper(string path) {
        if (string.IsNullOrEmpty(path)) return;
        SystemParametersInfoW(0x0014, 0, path, 3); // SPI_SETDESKWALLPAPER | SPIF_UPDATEINIFILE | SPIF_SENDCHANGE
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Auto)]
    public struct MEMORYSTATUSEX {
        public uint dwLength;
        public uint dwMemoryLoad;
        public ulong ullTotalPhys;
        public ulong ullAvailPhys;
        public ulong ullTotalPageFile;
        public ulong ullAvailPageFile;
        public ulong ullTotalVirtual;
        public ulong ullAvailVirtual;
        public ulong ullAvailExtendedVirtual;
    }

    [DllImport("kernel32.dll", CharSet = CharSet.Auto, SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    public static extern bool GlobalMemoryStatusEx(ref MEMORYSTATUSEX lpBuffer);

    public static double GetTotalRamGB() {
        MEMORYSTATUSEX m = new MEMORYSTATUSEX();
        m.dwLength = (uint)Marshal.SizeOf(typeof(MEMORYSTATUSEX));
        if (GlobalMemoryStatusEx(ref m)) {
            return Math.Round(m.ullTotalPhys / 1073741824.0, 1);
        }
        return 0;
    }
}
'@ -ErrorAction Stop
    }
} catch {}

function Set-StayAwake([bool]$Enable) {
    try {
        if ('AutoDebloaterNative' -as [type]) {
            if ($Enable) {
                [void][AutoDebloaterNative]::SetThreadExecutionState([uint32]2147483649) # ES_CONTINUOUS | ES_SYSTEM_REQUIRED
            } else {
                [void][AutoDebloaterNative]::SetThreadExecutionState([uint32]2147483648) # ES_CONTINUOUS
            }
        }
    } catch {}
}

# Общее состояние между UI / Silent и фоновым потоком
$sync = [hashtable]::Synchronized(@{
    AppVersion         = $appVersion
    SysDrive           = $sysDrive
    SysDriveLetter     = $sysDriveLetter
    SysRoot            = $sysRoot
    PCName             = $pcName
    OSBuild            = $osBuild
    OSShortName        = $osShortName
    IsWin11            = $isWin11
    FreeGBStart        = $freeGBStart
    Lang               = $initialLang
    Dict               = $L
    LogQueue           = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
    WorkDir            = $workDir
    LogAll             = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
    RunLog             = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
    Progress           = 0
    StatusKey          = if ($hasSavedSettings) { 'StLoadedSettings' } else { 'StReady' }
    StatusArgs         = @()
    Step1              = 'wait'
    Step2              = 'wait'
    Step3              = 'wait'
    Step4              = 'wait'
    ProfilesDone       = 0
    ProfilesTotal      = 0
    FreedMB            = -1.0
    ElapsedSec         = 0
    IsRunning          = $false
    IsFinished         = $false
    IsAuditMode        = $false
    AuditFinished      = $false
    HasError           = $false
    CancelRequested    = $false
    WasCancelled       = $false
    HasConfig          = $hasConfig
    CfgPath            = $cfgPath
    HasLocalWinUtil    = $hasLocalWinUtil
    LocalWinUtilPath   = $localWinUtilPath
    OptRestore         = $true
    OptWinUtil         = $true
    OptPolicies        = $true
    OptProvisioned     = $false
    OptRemoveOneDrive  = $false
    OptBrowserNoPass   = $false
    OptClassPower      = $false
    OptHiber           = $false
    OptProfiles        = $true
    OptVisuals         = $false
    OptStaleProfiles   = $false
    OptBrowsers        = $true
    OptAppCaches       = $false
    OptHistory         = $false
    OptSysClean        = $true
    OptWinSxS          = $false
    OptNetPrint        = $false
    OptDomainSync      = $false
    OptSfcDism         = $false
    KbdCatalog          = $kbdCatalog
    OptDefaultWallpaper = $false
    OptKeyboard         = $false
    KbdLayouts          = @($initKbdLayouts)
    KbdDefault          = $initKbdDefault
    OptKbdReplace       = $false
    OptRestartExplorer  = $false
    OptAutoSaveLog      = $true
    OptInventoryCsv     = $true
    IsSilent            = $cliSilent
    StaleDays           = $cliStaleDays
    LiveLogPath         = ''
    RunWarnCount        = 0
    RunErrCount         = 0
    InvRecord           = $null
    PostAction         = 'none'
    OptShutdown        = $false
    LogFilter          = 'all'
    ActiveProc         = $null
})

# Применяем сохранённые настройки из settings.json (полная обратная совместимость с v1.1!)
if ($savedSettings) {
    $optNames = @('OptRestore','OptWinUtil','OptPolicies','OptProvisioned','OptRemoveOneDrive','OptBrowserNoPass','OptClassPower','OptHiber','OptProfiles','OptVisuals','OptStaleProfiles','OptDefaultWallpaper','OptKeyboard','OptKbdReplace','OptBrowsers','OptAppCaches','OptHistory','OptSysClean','OptWinSxS','OptNetPrint','OptDomainSync','OptSfcDism','OptRestartExplorer','OptAutoSaveLog','OptInventoryCsv')
    foreach ($n in $optNames) {
        if ($null -ne $savedSettings.$n) { $sync[$n] = [bool]$savedSettings.$n }
    }
    if ($savedSettings.KbdLayouts) {
        $validL = [System.Collections.Generic.List[string]]::new()
        foreach ($lid in @($savedSettings.KbdLayouts)) {
            $ls = "$lid".Trim().ToLower()
            if ($kbdById.ContainsKey($ls) -and (-not $validL.Contains($ls))) { $validL.Add($ls) }
        }
        if ($validL.Count -gt 0) { $sync.KbdLayouts = $validL.ToArray() }
    }
    if ($savedSettings.KbdDefault -and $kbdById.ContainsKey("$($savedSettings.KbdDefault)".Trim().ToLower())) {
        $defCand = "$($savedSettings.KbdDefault)".Trim().ToLower()
        if ($sync.KbdLayouts -notcontains $defCand) { $sync.KbdLayouts = @($defCand) + @($sync.KbdLayouts) }
        $sync.KbdDefault = $defCand
    } elseif ($sync.KbdLayouts.Count -gt 0 -and ($sync.KbdLayouts -notcontains $sync.KbdDefault)) {
        $sync.KbdDefault = $sync.KbdLayouts[0]
    }
    # Обратная совместимость со старым полем OptLatvianKbd
    if (($null -eq $savedSettings.OptKeyboard) -and ($null -ne $savedSettings.OptLatvianKbd) -and ([bool]$savedSettings.OptLatvianKbd)) {
        $sync.OptKeyboard = $true
        $sync.KbdLayouts  = @('lv-std')
        $sync.KbdDefault  = 'lv-std'
    }
    if ($savedSettings.PostAction -and ($savedSettings.PostAction -in @('none', 'reboot', 'shutdown'))) {
        $sync.PostAction  = [string]$savedSettings.PostAction
        $sync.OptShutdown = ($sync.PostAction -eq 'shutdown')
    } elseif ($null -ne $savedSettings.OptShutdown) {
        $sync.OptShutdown = [bool]$savedSettings.OptShutdown
        $sync.PostAction  = if ($sync.OptShutdown) { 'shutdown' } else { 'none' }
    }
    if ($savedSettings.LogFilter -and ($savedSettings.LogFilter -in @('all', 'compact', 'summary'))) {
        $sync.LogFilter = [string]$savedSettings.LogFilter
    }
}

function Set-SyncPreset([string]$mode) {
    switch ($mode) {
        'safe' {
            $sync.OptRestore = $true;  $sync.OptWinUtil = $true;  $sync.OptPolicies = $true;  $sync.OptProvisioned = $false
            $sync.OptHiber   = $false; $sync.OptProfiles = $true; $sync.OptVisuals  = $false; $sync.OptBrowsers    = $true
            $sync.OptAppCaches = $false; $sync.OptHistory = $false; $sync.OptSysClean = $true; $sync.OptWinSxS = $false
            $sync.OptNetPrint = $false; $sync.OptDomainSync = $false; $sync.OptSfcDism = $false; $sync.OptRestartExplorer = $false
            $sync.OptDefaultWallpaper = $false; $sync.OptKeyboard = $false; $sync.OptRemoveOneDrive = $false
            $sync.OptBrowserNoPass = $false; $sync.OptClassPower = $false; $sync.OptStaleProfiles = $false
            $sync.PostAction = 'none'; $sync.OptShutdown = $false
        }
        'full' {
            $sync.OptRestore = $true;  $sync.OptWinUtil = $true;  $sync.OptPolicies = $true;  $sync.OptProvisioned = $true
            $sync.OptHiber   = $true;  $sync.OptProfiles = $true; $sync.OptVisuals  = $true;  $sync.OptBrowsers    = $true
            $sync.OptAppCaches = $true; $sync.OptHistory = $true; $sync.OptSysClean = $true; $sync.OptWinSxS = $false
            $sync.OptNetPrint = $true; $sync.OptDomainSync = $false; $sync.OptSfcDism = $false; $sync.OptRestartExplorer = $false
            $sync.OptDefaultWallpaper = $false; $sync.OptKeyboard = $false; $sync.OptRemoveOneDrive = $false
            $sync.OptBrowserNoPass = $false; $sync.OptClassPower = $false; $sync.OptStaleProfiles = $false
            $sync.PostAction = 'shutdown'; $sync.OptShutdown = $true
        }
        'clean' {
            $sync.OptRestore = $false; $sync.OptWinUtil = $false; $sync.OptPolicies = $false; $sync.OptProvisioned = $false
            $sync.OptHiber   = $false; $sync.OptProfiles = $false;$sync.OptVisuals  = $false; $sync.OptBrowsers    = $true
            $sync.OptAppCaches = $true; $sync.OptHistory = $false; $sync.OptSysClean = $true; $sync.OptWinSxS = $false
            $sync.OptNetPrint = $true; $sync.OptDomainSync = $false; $sync.OptSfcDism = $false; $sync.OptRestartExplorer = $false
            $sync.OptDefaultWallpaper = $false; $sync.OptKeyboard = $false; $sync.OptRemoveOneDrive = $false
            $sync.OptBrowserNoPass = $false; $sync.OptClassPower = $false; $sync.OptStaleProfiles = $false
            $sync.PostAction = 'none'; $sync.OptShutdown = $false
        }
    }
}

# CLI-переопределения поверх дефолтов / settings.json
if ($cliPreset)     { Set-SyncPreset $cliPreset }
if ($cliWinSxS)     { $sync.OptWinSxS           = $true }
if ($cliRepair)     { $sync.OptSfcDism          = $true }
if ($cliWallpaper)   { $sync.OptDefaultWallpaper = $true }
if ($cliNoOneDrive)  { $sync.OptRemoveOneDrive   = $true }
if ($cliAppCaches)   { $sync.OptAppCaches        = $true }
if ($cliCleanStale)  { $sync.OptStaleProfiles    = $true }
if ($cliNoPass)      { $sync.OptBrowserNoPass    = $true }
if ($cliClassPower)  { $sync.OptClassPower       = $true }
if ($cliDomainSync)  { $sync.OptDomainSync       = $true }
if ($cliNoInventory) { $sync.OptInventoryCsv     = $false }
if ($cliLatvian) {
    $sync.OptKeyboard = $true
    $sync.KbdLayouts  = @('lv-std')
    $sync.KbdDefault  = 'lv-std'
}
if ($cliKbdRaw) {
    $parsedIds = [System.Collections.Generic.List[string]]::new()
    foreach ($tok in ($cliKbdRaw -split '[,;+]')) {
        $tid = $tok.Trim().ToLower()
        if ($tid -eq 'lv') { $tid = 'lv-std' }
        elseif ($tid -eq 'en') { $tid = 'en-us' }
        if ($kbdById.ContainsKey($tid) -and (-not $parsedIds.Contains($tid))) { $parsedIds.Add($tid) }
    }
    if ($parsedIds.Count -gt 0) {
        $sync.OptKeyboard = $true
        $sync.KbdLayouts  = $parsedIds.ToArray()
        $sync.KbdDefault  = $parsedIds[0]
    }
}
if ($cliKbdReplace) { $sync.OptKbdReplace = $true }
if ($cliReboot)     { $sync.PostAction  = 'reboot';   $sync.OptShutdown = $false }
if ($cliShutdown)   { $sync.PostAction  = 'shutdown'; $sync.OptShutdown = $true }
if ($cliNoShutdown) { $sync.PostAction  = 'none';     $sync.OptShutdown = $false }

$script:cleanupTriggered = $false
$script:skipSelfCleanup  = $false
function Invoke-SelfCleanup {
    if ($script:cleanupTriggered -or $script:skipSelfCleanup) { return }
    if (-not $workDir -or ((Split-Path -Leaf $workDir) -notmatch '^ADUI_[0-9a-fA-F]+$')) { return }
    $script:cleanupTriggered = $true
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'cmd.exe'
    $psi.Arguments = "/c timeout /t 2 /nobreak >nul & rmdir /s /q `"$workDir`""
    $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
    $psi.CreateNoWindow = $true
    [System.Diagnostics.Process]::Start($psi) | Out-Null
}

function Format-CsvField([object]$Value) {
    $s = if ($null -eq $Value) { '' } else { "$Value" }
    $s = $s -replace "`r`n|`r|`n", ' '
    if ($s.Contains(',') -or $s.Contains('"')) {
        return '"' + $s.Replace('"', '""') + '"'
    }
    return $s
}

function Write-InventoryCsvRow {
    param([string]$TargetDir, [hashtable]$Rec)
    if (-not $TargetDir -or -not $Rec -or (-not (Test-Path -LiteralPath $TargetDir))) { return $null }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $header = 'Date,Time,Mode,PCName,OS,Build,CPU,RAM_GB,DiskModel,DiskHealth,FreeBefore_GB,FreeAfter_GB,Freed_GB,Policies,OneDrivePolicy,OneDriveTasks,OneDriveProfiles,BrowserNoPass,StaleProfiles180d,ProfilesTotal,Duration_Sec,Warnings,Errors'
    $cols = @(
        (Format-CsvField $Rec.Date),
        (Format-CsvField $Rec.Time),
        (Format-CsvField $Rec.Mode),
        (Format-CsvField $Rec.PCName),
        (Format-CsvField $Rec.OS),
        (Format-CsvField $Rec.Build),
        (Format-CsvField $Rec.CPU),
        (Format-CsvField ([string]::Format($inv, '{0:0.0}', [double]$Rec.RAM_GB))),
        (Format-CsvField $Rec.DiskModel),
        (Format-CsvField $Rec.DiskHealth),
        (Format-CsvField ([string]::Format($inv, '{0:0.0}', [double]$Rec.FreeBefore_GB))),
        (Format-CsvField ([string]::Format($inv, '{0:0.0}', [double]$Rec.FreeAfter_GB))),
        (Format-CsvField ([string]::Format($inv, '{0:0.00}', [double]$Rec.Freed_GB))),
        (Format-CsvField $Rec.Policies),
        (Format-CsvField $Rec.OneDrivePolicy),
        (Format-CsvField $Rec.OneDriveTasks),
        (Format-CsvField $Rec.OneDriveProfiles),
        (Format-CsvField $Rec.BrowserNoPass),
        (Format-CsvField $Rec.StaleProfiles180d),
        (Format-CsvField $Rec.ProfilesTotal),
        (Format-CsvField $Rec.Duration_Sec),
        (Format-CsvField $Rec.Warnings),
        (Format-CsvField $Rec.Errors)
    )
    $rowLine = ($cols -join ',') + "`r`n"

    $logsDir = Join-Path $TargetDir 'Logs'
    if (-not (Test-Path -LiteralPath $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }
    $csvPath = Join-Path $logsDir 'Inventory.csv'

    # Эксклюзивная блокировка файла с повторами и случайной задержкой (jitter) — безопасно для всего класса по сети
    $rng = New-Object System.Random
    for ($attempt = 1; $attempt -le 25; $attempt++) {
        $fs = $null
        try {
            $fs = [System.IO.FileStream]::new(
                $csvPath,
                [System.IO.FileMode]::OpenOrCreate,
                [System.IO.FileAccess]::ReadWrite,
                [System.IO.FileShare]::None
            )
            $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
            if ($fs.Length -eq 0) {
                $bom = [byte[]](0xEF, 0xBB, 0xBF)
                $fs.Write($bom, 0, $bom.Length)
                $hBytes = $utf8NoBom.GetBytes($header + "`r`n")
                $fs.Write($hBytes, 0, $hBytes.Length)
            } else {
                $null = $fs.Seek(0, [System.IO.SeekOrigin]::End)
            }
            $rBytes = $utf8NoBom.GetBytes($rowLine)
            $fs.Write($rBytes, 0, $rBytes.Length)
            $fs.Flush()
            return $csvPath
        } catch [System.IO.IOException] {
            Start-Sleep -Milliseconds ($rng.Next(150, 501))
        } catch {
            return $null
        } finally {
            if ($fs) { try { $fs.Close(); $fs.Dispose() } catch {} }
        }
    }
    return $null
}

# Общий рабочий скрипт (выполняется как в фоновом Runspace GUI, так и синхронно в /silent режиме)
$workerScript = {
    param($sync)

    function Get-Tr($key) {
        return $sync.Dict[$sync.Lang][$key]
    }

    function Write-Log {
        param([string]$msg, [bool]$IsVerbose = $false)
        $ts   = (Get-Date).ToString('HH:mm:ss')
        $line = "[$ts] $msg"
        $isSummary = (-not $IsVerbose) -and ($msg -match '^===|^---|^\[\d/\d\]|\[VERIFIED\]|\[OK\]|\[WARN\]|\[ERROR\]|\[SKIP\]|\[Audit\]|\[Аудит\]|\[UPDATE\]|\[CANCEL\]|\[INFO\]|^Done!|^Готово!')
        if (-not $IsVerbose) {
            if ($line -match '\[ERROR\]') { $sync.RunErrCount++ }
            elseif ($line -match '\[WARN\]') { $sync.RunWarnCount++ }
        }
        $sync.LogQueue.Enqueue([pscustomobject]@{ Text = $line; Verbose = $IsVerbose; Summary = $isSummary })
        $sync.LogAll.Enqueue($line)
        $sync.RunLog.Enqueue($line)
        if ($sync.LiveLogPath) {
            try { [System.IO.File]::AppendAllText($sync.LiveLogPath, ($line + "`r`n"), [System.Text.UTF8Encoding]::new($false)) } catch {}
        }
    }

    function Format-DurationText([int]$TotalSec) {
        if ($TotalSec -lt 0) { $TotalSec = 0 }
        if ($TotalSec -ge 60) {
            $m = [math]::Floor($TotalSec / 60)
            $s = $TotalSec % 60
            return [string]::Format((Get-Tr 'TimeMinSec'), $m, $s)
        }
        return [string]::Format((Get-Tr 'TimeSec'), $TotalSec)
    }

    function Test-Cancelled {
        if ($sync.CancelRequested) {
            if (-not $sync.WasCancelled) {
                $sync.WasCancelled = $true
                Write-Log (Get-Tr 'LogCancelled')
            }
            return $true
        }
        return $false
    }

    function Convert-RegToDotNetPath([string]$RegPath) {
        if ($RegPath -like 'HKLM\*') { return 'HKEY_LOCAL_MACHINE\' + $RegPath.Substring(5) }
        if ($RegPath -like 'HKU\*')  { return 'HKEY_USERS\' + $RegPath.Substring(4) }
        if ($RegPath -like 'HKCU\*') { return 'HKEY_CURRENT_USER\' + $RegPath.Substring(5) }
        return $RegPath
    }

    function Open-DotNetRegKey {
        param([string]$RegPath, [bool]$Writable = $false, [bool]$Create = $false)
        $base = $null
        $sub  = ''
        if ($RegPath -like 'HKLM\*') {
            $base = [Microsoft.Win32.Registry]::LocalMachine
            $sub  = $RegPath.Substring(5)
        } elseif ($RegPath -like 'HKU\*') {
            $base = [Microsoft.Win32.Registry]::Users
            $sub  = $RegPath.Substring(4)
        } elseif ($RegPath -like 'HKCU\*') {
            $base = [Microsoft.Win32.Registry]::CurrentUser
            $sub  = $RegPath.Substring(5)
        } else {
            return $null
        }
        try {
            if ($Create) { return $base.CreateSubKey($sub) }
            return $base.OpenSubKey($sub, $Writable)
        } catch {
            return $null
        }
    }

    function Set-RegVal {
        param([string]$RegPath, [string]$Name, [object]$Value, [string]$Type = 'REG_DWORD')
        try {
            $dnPath = Convert-RegToDotNetPath $RegPath
            switch ($Type) {
                'REG_DWORD' {
                    [Microsoft.Win32.Registry]::SetValue($dnPath, $Name, [int]$Value, [Microsoft.Win32.RegistryValueKind]::DWord)
                }
                'REG_MULTI_SZ' {
                    [Microsoft.Win32.Registry]::SetValue($dnPath, $Name, [string[]]$Value, [Microsoft.Win32.RegistryValueKind]::MultiString)
                }
                default {
                    [Microsoft.Win32.Registry]::SetValue($dnPath, $Name, [string]$Value, [Microsoft.Win32.RegistryValueKind]::String)
                }
            }
            return $true
        } catch {
            return $false
        }
    }

    function Test-RegVal {
        param([string]$RegPath, [string]$Name, [string]$Expected)
        try {
            $dnPath = Convert-RegToDotNetPath $RegPath
            $val    = [Microsoft.Win32.Registry]::GetValue($dnPath, $Name, $null)
            if ($null -eq $val) { return $false }
            return ("$val" -eq "$Expected")
        } catch {
            return $false
        }
    }

    function Get-RegValueNames([string]$RegPath) {
        $k = Open-DotNetRegKey -RegPath $RegPath -Writable $false -Create $false
        if (-not $k) { return @() }
        try {
            return @($k.GetValueNames())
        } catch {
            return @()
        } finally {
            $k.Close()
            $k.Dispose()
        }
    }

    function Get-RegValueRaw([string]$RegPath, [string]$Name) {
        try {
            $dnPath = Convert-RegToDotNetPath $RegPath
            return [Microsoft.Win32.Registry]::GetValue($dnPath, $Name, $null)
        } catch {
            return $null
        }
    }

    function Remove-RegVal([string]$RegPath, [string]$Name) {
        $k = Open-DotNetRegKey -RegPath $RegPath -Writable $true -Create $false
        if (-not $k) { return $false }
        try {
            $k.DeleteValue($Name, $false)
            return $true
        } catch {
            return $false
        } finally {
            $k.Close()
            $k.Dispose()
        }
    }

    function Ensure-RegKey([string]$RegPath) {
        $k = Open-DotNetRegKey -RegPath $RegPath -Writable $true -Create $true
        if ($k) { $k.Close(); $k.Dispose(); return $true }
        return $false
    }

    function Test-RegKeyExists([string]$RegPath) {
        $k = Open-DotNetRegKey -RegPath $RegPath -Writable $false -Create $false
        if ($k) { $k.Close(); $k.Dispose(); return $true }
        return $false
    }

    function Get-RegSubKeyNames([string]$RegPath) {
        $k = Open-DotNetRegKey -RegPath $RegPath -Writable $false -Create $false
        if (-not $k) { return @() }
        try {
            return @($k.GetSubKeyNames())
        } catch {
            return @()
        } finally {
            $k.Close()
            $k.Dispose()
        }
    }

    function Remove-RegSubKey([string]$ParentRegPath, [string]$ChildName) {
        $k = Open-DotNetRegKey -RegPath $ParentRegPath -Writable $true -Create $false
        if (-not $k) { return $false }
        try {
            $k.DeleteSubKeyTree($ChildName, $false)
            return $true
        } catch {
            return $false
        } finally {
            $k.Close()
            $k.Dispose()
        }
    }

    function Test-Win11ClassicMenu([string]$RegRoot) {
        try {
            $dnPath = Convert-RegToDotNetPath "$RegRoot\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32"
            $val    = [Microsoft.Win32.Registry]::GetValue($dnPath, '', $null)
            return ($null -ne $val -and "$val" -eq '')
        } catch {
            return $false
        }
    }

    function Remove-DirFast([string]$DirPath) {
        if (-not $DirPath -or -not [System.IO.Directory]::Exists($DirPath)) { return }
        try {
            [System.IO.Directory]::Delete($DirPath, $true)
            return
        } catch {}
        try {
            Remove-Item -LiteralPath $DirPath -Recurse -Force -ErrorAction SilentlyContinue
        } catch {}
    }

    function Clear-DirContentsFast([string]$DirPath) {
        if (-not $DirPath -or -not [System.IO.Directory]::Exists($DirPath)) { return }
        try {
            foreach ($entry in [System.IO.Directory]::EnumerateFileSystemEntries($DirPath)) {
                try {
                    if ([System.IO.Directory]::Exists($entry)) {
                        Remove-DirFast $entry
                    } else {
                        [System.IO.File]::SetAttributes($entry, [System.IO.FileAttributes]::Normal)
                        [System.IO.File]::Delete($entry)
                    }
                } catch {}
            }
        } catch {}
    }

    function Get-DirSizeBytesFast([string]$RootDir) {
        if (-not $RootDir -or -not [System.IO.Directory]::Exists($RootDir)) { return [long]0 }
        [long]$total = 0
        $stack = [System.Collections.Generic.Stack[string]]::new()
        $stack.Push($RootDir)
        while ($stack.Count -gt 0) {
            $cur = $stack.Pop()
            try {
                foreach ($f in [System.IO.Directory]::EnumerateFiles($cur)) {
                    try { $total += ([System.IO.FileInfo]::new($f)).Length } catch {}
                }
                foreach ($d in [System.IO.Directory]::EnumerateDirectories($cur)) {
                    $stack.Push($d)
                }
            } catch {}
        }
        return $total
    }

    function Get-OnlineWinUtilFile([string]$Url, [string]$OutPath) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $req = [System.Net.HttpWebRequest]::Create($Url)
            $req.Method           = 'GET'
            $req.Timeout          = 6000
            $req.ReadWriteTimeout = 10000
            $req.UserAgent        = "AutoDebloaterUI/$($sync.AppVersion)"
            $resp = $req.GetResponse()
            try {
                $sr = [System.IO.StreamReader]::new($resp.GetResponseStream(), [System.Text.Encoding]::UTF8)
                try {
                    $content = $sr.ReadToEnd()
                } finally {
                    $sr.Close()
                    $sr.Dispose()
                }
            } finally {
                $resp.Close()
            }
            if ($content -and $content.Length -gt 15000) {
                [System.IO.File]::WriteAllText($OutPath, $content.TrimStart([char]0xFEFF), [System.Text.UTF8Encoding]::new($true))
                return $true
            }
            return $false
        } catch {
            return $false
        }
    }

    function Invoke-SilentProcWait {
        param([string]$ExePath, [string]$Arguments, [int]$TimeoutSec = 60)
        if ($sync.CancelRequested -or (-not [System.IO.File]::Exists($ExePath))) { return -1 }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName        = $ExePath
        $psi.Arguments       = $Arguments
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow  = $true
        $psi.WindowStyle     = [System.Diagnostics.ProcessWindowStyle]::Hidden
        $proc = $null
        try {
            $proc = [System.Diagnostics.Process]::Start($psi)
            if (-not $proc) { return -1 }
            $sync.ActiveProc = $proc
            $waitSw = [System.Diagnostics.Stopwatch]::StartNew()
            while (-not $proc.HasExited) {
                if ($sync.CancelRequested -or ($waitSw.Elapsed.TotalSeconds -ge $TimeoutSec)) {
                    try { $proc.Kill() } catch {}
                    break
                }
                Start-Sleep -Milliseconds 250
            }
            if ($proc.HasExited) { return $proc.ExitCode }
            return -1
        } catch {
            return -1
        } finally {
            $sync.ActiveProc = $null
            if ($proc) { try { $proc.Dispose() } catch {} }
        }
    }

    function Stop-ServiceReliable([string]$SvcName, [int]$MaxSeconds = 15) {
        $svc = Get-Service -Name $SvcName -ErrorAction SilentlyContinue
        if (-not $svc) { return @{ Exists = $false; WasRunning = $false; Status = 'NotFound' } }
        $wasRunning = ($svc.Status -eq 'Running' -or $svc.Status -eq 'StartPending')
        if ($svc.Status -ne 'Stopped') {
            # Неблокирующий запрос остановки через sc.exe — гарантированно соблюдает таймаут и не зависает на wuauserv
            sc.exe stop $SvcName >$null 2>&1
            $waitSw = [System.Diagnostics.Stopwatch]::StartNew()
            while ($waitSw.Elapsed.TotalSeconds -lt $MaxSeconds) {
                if ($sync.CancelRequested) { break }
                Start-Sleep -Milliseconds 350
                $svc.Refresh()
                if ($svc.Status -eq 'Stopped') { break }
            }
        }
        $svc.Refresh()
        return @{ Exists = $true; WasRunning = $wasRunning; Status = "$($svc.Status)" }
    }

    function Get-OneDriveTasksCountFast {
        $ts = $null
        try {
            $ts = New-Object -ComObject 'Schedule.Service'
            $ts.Connect()
            $count = 0
            $stack = [System.Collections.Generic.Stack[object]]::new()
            $stack.Push($ts.GetFolder('\'))
            while ($stack.Count -gt 0) {
                $fld = $stack.Pop()
                try {
                    foreach ($taskItem in $fld.GetTasks(1)) {
                        if ($taskItem.Name -like '*OneDrive*') { $count++ }
                    }
                    foreach ($sf in $fld.GetFolders(0)) {
                        $stack.Push($sf)
                    }
                } catch {}
            }
            return $count
        } catch {
            try { return @(Get-ScheduledTask -TaskName '*OneDrive*' -ErrorAction SilentlyContinue).Count } catch { return 0 }
        } finally {
            if ($ts) { try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($ts) } catch {} }
        }
    }

    function Remove-OneDriveTasksFast {
        $removed = 0
        $ts = $null
        try {
            $ts = New-Object -ComObject 'Schedule.Service'
            $ts.Connect()
            $stack = [System.Collections.Generic.Stack[object]]::new()
            $stack.Push($ts.GetFolder('\'))
            while ($stack.Count -gt 0) {
                if ($sync.CancelRequested) { break }
                $fld = $stack.Pop()
                try {
                    $toDel = [System.Collections.Generic.List[string]]::new()
                    foreach ($taskItem in $fld.GetTasks(1)) {
                        if ($taskItem.Name -like '*OneDrive*') { $toDel.Add([string]$taskItem.Name) }
                    }
                    foreach ($tn in $toDel) {
                        if ($sync.CancelRequested) { break }
                        try { $fld.DeleteTask($tn, 0); $removed++ } catch {}
                    }
                    foreach ($sf in $fld.GetFolders(0)) {
                        $stack.Push($sf)
                    }
                } catch {}
            }
            return $removed
        } catch {
            try {
                $odTasks = @(Get-ScheduledTask -TaskName '*OneDrive*' -ErrorAction SilentlyContinue)
                foreach ($ot in $odTasks) {
                    if ($sync.CancelRequested) { break }
                    try {
                        Unregister-ScheduledTask -TaskName $ot.TaskName -TaskPath $ot.TaskPath -Confirm:$false -ErrorAction Stop
                        $removed++
                    } catch {}
                }
            } catch {}
            return $removed
        } finally {
            if ($ts) { try { [void][System.Runtime.InteropServices.Marshal]::ReleaseComObject($ts) } catch {} }
        }
    }

    function Get-HardwareSummaryFast {
        $cpuName = "$(Get-RegValueRaw 'HKLM\HARDWARE\DESCRIPTION\System\CentralProcessor\0' 'ProcessorNameString')"
        $cpuName = ($cpuName -replace '\s+', ' ').Trim()
        if (-not $cpuName) { $cpuName = 'Unknown' }

        $ramGB = 0.0
        try {
            if ('AutoDebloaterNative' -as [type]) {
                $ramGB = [AutoDebloaterNative]::GetTotalRamGB()
            }
        } catch {}
        if ($ramGB -le 0) {
            try {
                Add-Type -AssemblyName Microsoft.VisualBasic -ErrorAction SilentlyContinue
                $ci = New-Object Microsoft.VisualBasic.Devices.ComputerInfo
                $ramGB = [math]::Round(($ci.TotalPhysicalMemory / 1GB), 1)
            } catch {}
        }

        $diskModel  = 'Unknown'
        $diskHealth = 'Unknown'
        try {
            $sysDiskNum = $null
            if (Get-Command Get-Partition -ErrorAction SilentlyContinue) {
                $sp = Get-Partition -DriveLetter $sync.SysDriveLetter -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($sp) { $sysDiskNum = $sp.DiskNumber }
            }
            if (Get-Command Get-PhysicalDisk -ErrorAction SilentlyContinue) {
                $pDisks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue)
                $pd = $null
                if ($null -ne $sysDiskNum) {
                    $pd = $pDisks | Where-Object { "$($_.DeviceId)" -eq "$sysDiskNum" } | Select-Object -First 1
                }
                if (-not $pd) { $pd = $pDisks | Select-Object -First 1 }
                if ($pd) {
                    $mt = if ($pd.MediaType -and $pd.MediaType -ne 'Unspecified') { " ($($pd.MediaType))" } else { '' }
                    $sz = if ($pd.Size -gt 0) { " $([math]::Round($pd.Size / 1GB, 0))GB" } else { '' }
                    $diskModel  = ("$($pd.FriendlyName)$sz$mt").Trim()
                    $diskHealth = if ($pd.HealthStatus) { "$($pd.HealthStatus)" } else { 'Unknown' }
                }
            }
        } catch {}

        return @{ CPU = $cpuName; RAM_GB = $ramGB; DiskModel = $diskModel; DiskHealth = $diskHealth }
    }

    function Convert-RegFileTime([object]$HighVal, [object]$LowVal) {
        if ($null -eq $HighVal -or $null -eq $LowVal) { return $null }
        try {
            $h = [int64][uint32]$HighVal
            $l = [int64][uint32]$LowVal
            $ft = ($h -shl 32) -bor $l
            if ($ft -le 0) { return $null }
            return [DateTime]::FromFileTime($ft)
        } catch {
            return $null
        }
    }

    function Get-LocalAdminSids {
        $sids = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        try {
            if (Get-Command Get-LocalGroupMember -ErrorAction SilentlyContinue) {
                foreach ($m in @(Get-LocalGroupMember -SID 'S-1-5-32-544' -ErrorAction Stop)) {
                    if ($m.SID -and $m.SID.Value) { [void]$sids.Add([string]$m.SID.Value) }
                }
            }
        } catch {}
        if ($sids.Count -eq 0) {
            try {
                $admSid  = New-Object System.Security.Principal.SecurityIdentifier('S-1-5-32-544')
                $admName = ($admSid.Translate([System.Security.Principal.NTAccount]).Value -split '\\')[-1]
                $grp     = [ADSI]"WinNT://./$admName,group"
                foreach ($mem in @($grp.Invoke('Members'))) {
                    try {
                        $mSidBytes = $mem.GetType().InvokeMember('objectSid', 'GetProperty', $null, $mem, $null)
                        if ($mSidBytes) {
                            $mSid = New-Object System.Security.Principal.SecurityIdentifier($mSidBytes, 0)
                            [void]$sids.Add($mSid.Value)
                        }
                    } catch {}
                }
            } catch {}
        }
        return $sids
    }

    function Get-StaleProfileCandidates([int]$DaysThreshold = 180) {
        $cutoff    = (Get-Date).AddDays(-$DaysThreshold)
        $curSid    = ''
        try { $curSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value } catch {}
        $adminSids = Get-LocalAdminSids

        # Жёсткий белый список защищённых профилей + RID 500 + локальные администраторы + exclude_profiles.txt
        $whitelist = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($w in @('administrator', 'admin', 'default', 'public', 'all users', 'default user', 'defaultuser0', 'localservice', 'networkservice', 'systemprofile')) {
            [void]$whitelist.Add($w)
        }
        $exFile = Join-Path $sync.WorkDir 'exclude_profiles.txt'
        if ([System.IO.File]::Exists($exFile)) {
            try {
                foreach ($lineEx in [System.IO.File]::ReadAllLines($exFile, [System.Text.Encoding]::UTF8)) {
                    $trimmed = $lineEx.Trim()
                    if ($trimmed -and (-not $trimmed.StartsWith('#'))) { [void]$whitelist.Add($trimmed) }
                }
            } catch {}
        }

        $res    = [System.Collections.Generic.List[object]]::new()
        $plPath = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
        $plKey  = Open-DotNetRegKey -RegPath $plPath -Writable $false -Create $false
        if (-not $plKey) { return $res.ToArray() }
        try {
            foreach ($sid in $plKey.GetSubKeyNames()) {
                if ($sid -notmatch '^S-1-5-21-') { continue }
                if ($sid -match '-500$') { continue }
                if ($curSid -and ($sid -ieq $curSid)) { continue }
                if ($adminSids -and $adminSids.Contains($sid)) { continue }
                # Если куст SID сейчас загружен в HKU — пользователь активен, пропускаем!
                if (Test-RegKeyExists "HKU\$sid") { continue }

                $sk = $plKey.OpenSubKey($sid, $false)
                if (-not $sk) { continue }
                try {
                    $pImg = $sk.GetValue('ProfileImagePath')
                    if (-not $pImg) { continue }
                    $expPath = [Environment]::ExpandEnvironmentVariables("$pImg").TrimEnd('\')
                    if (-not [System.IO.Directory]::Exists($expPath)) { continue }

                    $leafName = Split-Path -Leaf $expPath
                    if ($whitelist.Contains($leafName) -or ($leafName -match '^administrator(\.|$)')) { continue }

                    # Используем реальную дату входа Windows ProfileList (иммунную к нашим reg load!), с фоллбэком на NTUSER.DAT
                    $loadDt   = Convert-RegFileTime ($sk.GetValue('LocalProfileLoadTimeHigh'))   ($sk.GetValue('LocalProfileLoadTimeLow'))
                    $unloadDt = Convert-RegFileTime ($sk.GetValue('LocalProfileUnloadTimeHigh')) ($sk.GetValue('LocalProfileUnloadTimeLow'))
                    $lastUse  = $null
                    if ($loadDt -and $unloadDt) {
                        $lastUse = if ($unloadDt -gt $loadDt) { $unloadDt } else { $loadDt }
                    } elseif ($loadDt) {
                        $lastUse = $loadDt
                    } elseif ($unloadDt) {
                        $lastUse = $unloadDt
                    } else {
                        $ntu = Join-Path $expPath 'NTUSER.DAT'
                        if ([System.IO.File]::Exists($ntu)) {
                            $lastUse = [System.IO.File]::GetLastWriteTime($ntu)
                        }
                    }

                    if ($lastUse -and ($lastUse -lt $cutoff)) {
                        $res.Add([pscustomobject]@{
                            SID      = $sid
                            Name     = $leafName
                            FullName = $expPath
                            LastUsed = $lastUse
                        })
                    }
                } finally {
                    $sk.Close()
                    $sk.Dispose()
                }
            }
        } finally {
            $plKey.Close()
            $plKey.Dispose()
        }
        return $res.ToArray()
    }

    function Get-TargetUserProfiles {
        $plPath  = 'HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
        $profDir = Get-RegValueRaw $plPath 'ProfilesDirectory'
        if ($profDir) { $profDir = [Environment]::ExpandEnvironmentVariables("$profDir") } else { $profDir = "$($sync.SysDrive)\Users" }
        $defDir  = Get-RegValueRaw $plPath 'Default'
        if ($defDir) { $defDir = [Environment]::ExpandEnvironmentVariables("$defDir") } else { $defDir = Join-Path $profDir 'Default' }

        $excluded  = @('public', 'all users', 'default user', 'defaultuser0')
        $seen      = @{}
        $sidByPath = @{}
        $result    = [System.Collections.Generic.List[object]]::new()

        $addPath = {
            param([string]$FullPath)
            if (-not $FullPath) { return }
            $cleanPath = $FullPath.TrimEnd('\')
            if (-not [System.IO.Directory]::Exists($cleanPath)) { return }
            $name = Split-Path -Leaf $cleanPath
            $low  = $name.ToLower()
            if ($excluded -contains $low) { return }
            if ($low -match '^temp(\.|$)' -or $low -like '*.bak') { return }
            $key = $cleanPath.ToLower()
            if (-not $seen.ContainsKey($key)) {
                $seen[$key] = $true
                $result.Add([pscustomobject]@{ Name = $name; FullName = $cleanPath })
            }
        }

        # Быстрое и WMI-независимое чтение ProfileList из реестра (<2 мс, O(1) карта Path -> SID)
        $plKey = Open-DotNetRegKey -RegPath $plPath -Writable $false -Create $false
        if ($plKey) {
            try {
                foreach ($sid in $plKey.GetSubKeyNames()) {
                    if ($sid -notmatch '^S-1-5-21-') { continue }
                    $sk = $plKey.OpenSubKey($sid, $false)
                    if ($sk) {
                        try {
                            $pImg = $sk.GetValue('ProfileImagePath')
                            if ($pImg) {
                                $expPath = [Environment]::ExpandEnvironmentVariables("$pImg").TrimEnd('\')
                                $sidByPath[$expPath.ToLower()] = $sid
                                & $addPath $expPath
                            }
                        } finally {
                            $sk.Close()
                            $sk.Dispose()
                        }
                    }
                }
            } finally {
                $plKey.Close()
                $plKey.Dispose()
            }
        }

        # Дополняем профилями из ProfilesDirectory + шаблон Default
        if ([System.IO.Directory]::Exists($profDir)) {
            foreach ($dirPath in [System.IO.Directory]::GetDirectories($profDir)) {
                & $addPath $dirPath
            }
        }
        & $addPath $defDir

        return @{ Profiles = $result.ToArray(); SidByPath = $sidByPath }
    }

    $script:hiveSeq = 0

    function Mount-ProfileHive {
        param($Profile, $SidByPath)
        $ntuser = Join-Path $Profile.FullName 'NTUSER.DAT'
        if (-not [System.IO.File]::Exists($ntuser)) { return $null }

        $pathKey = $Profile.FullName.TrimEnd('\').ToLower()
        if ($SidByPath -and $SidByPath.ContainsKey($pathKey)) {
            $sid = $SidByPath[$pathKey]
            $kTest = Open-DotNetRegKey -RegPath "HKU\$sid" -Writable $false -Create $false
            if ($kTest) {
                $kTest.Close()
                $kTest.Dispose()
                return @{ Root = "HKU\$sid"; Loaded = $false; HiveName = $null }
            }
        }

        $script:hiveSeq++
        $hiveName = "ADUI_$($script:hiveSeq)"
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            reg load "HKU\$hiveName" "$ntuser" >$null 2>&1
            if ($LASTEXITCODE -eq 0) {
                return @{ Root = "HKU\$hiveName"; Loaded = $true; HiveName = $hiveName }
            }
            if ($attempt -lt 3) { Start-Sleep -Milliseconds 700 }
        }
        return $null
    }

    function Dismount-ProfileHive($HiveInfo) {
        if ($HiveInfo -and $HiveInfo.Loaded -and $HiveInfo.HiveName) {
            $unloaded = $false
            foreach ($delayMs in @(100, 300, 600, 1000)) {
                [gc]::Collect()
                [gc]::WaitForPendingFinalizers()
                Start-Sleep -Milliseconds $delayMs
                reg unload "HKU\$($HiveInfo.HiveName)" >$null 2>&1
                if ($LASTEXITCODE -eq 0) { $unloaded = $true; break }
            }
            if (-not $unloaded) {
                Write-Log ([string]::Format((Get-Tr 'LogHiveUnloadErr'), $HiveInfo.HiveName))
            }
        }
    }

    function Clear-LeftoverAduiHives {
        try {
            [gc]::Collect()
            [gc]::WaitForPendingFinalizers()
            foreach ($hkName in @([Microsoft.Win32.Registry]::Users.GetSubKeyNames())) {
                if ($hkName -match '^ADUI_\d+$') {
                    Start-Sleep -Milliseconds 250
                    reg unload "HKU\$hkName" >$null 2>&1
                }
            }
        } catch {}
    }

    function Invoke-ExternalLogged {
        param([string]$ExePath, [string]$Arguments, [bool]$UseUtf8 = $false)
        if ($sync.CancelRequested) { return -1 }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName               = $ExePath
        $psi.Arguments              = $Arguments
        $psi.UseShellExecute        = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError  = $false
        $psi.CreateNoWindow         = $true
        try {
            if ($UseUtf8) {
                $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
            } else {
                $oemCp = [System.Globalization.CultureInfo]::CurrentCulture.TextInfo.OEMCodePage
                if ($oemCp -gt 0) { $psi.StandardOutputEncoding = [System.Text.Encoding]::GetEncoding($oemCp) }
            }
        } catch {}
        $proc = [System.Diagnostics.Process]::Start($psi)
        $sync.ActiveProc = $proc
        try {
            while (-not $proc.StandardOutput.EndOfStream) {
                if ($sync.CancelRequested) {
                    try { if (-not $proc.HasExited) { $proc.Kill() } } catch {}
                    break
                }
                $line = $proc.StandardOutput.ReadLine()
                if ($line) {
                    $clean = ($line -replace "`0", '').Trim()
                    if ($clean -and $clean -notmatch '^\[=+.*%\]$') {
                        $isBenignNoise  = ($clean -match 'leaving it unchanged\.?$|^\[\d{4}-\d{2}-\d{2}.*\]\s+\[ERROR\]\s+\[Tweaks\]\s+(at |type System\.)')
                        $isImportantExt = (-not $isBenignNoise) -and ($clean -match '\[ERROR\]|\[WARN\]|===|Finished with|Tweaks\s+\d+\s+item')
                        Write-Log "  $clean" (-not $isImportantExt)
                    }
                }
            }
            if (-not $proc.HasExited) { $proc.WaitForExit() }
            return $proc.ExitCode
        } catch {
            return -1
        } finally {
            $sync.ActiveProc = $null
        }
    }

    # Список системных политик HKLM (адаптивный под Win 10 / Win 11)
    $hklmPolicies = @(
        @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent';   Name = 'DisableWindowsConsumerFeatures'; Val = '1'; Type = 'REG_DWORD'; Label = 'CloudContent\DisableWindowsConsumerFeatures' },
        @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent';   Name = 'DisableSoftLanding';             Val = '1'; Type = 'REG_DWORD'; Label = 'CloudContent\DisableSoftLanding' },
        @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent';   Name = 'DisableCloudOptimizedContent';   Val = '1'; Type = 'REG_DWORD'; Label = 'CloudContent\DisableCloudOptimizedContent' },
        @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'; Name = 'TurnOffWindowsCopilot';          Val = '1'; Type = 'REG_DWORD'; Label = 'WindowsCopilot\TurnOffWindowsCopilot' },
        @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Edge';                   Name = 'StartupBoostEnabled';            Val = '0'; Type = 'REG_DWORD'; Label = 'Edge\StartupBoostEnabled' },
        @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Edge';                   Name = 'BackgroundModeEnabled';          Val = '0'; Type = 'REG_DWORD'; Label = 'Edge\BackgroundModeEnabled' },
        @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Edge';                   Name = 'HubsSidebarEnabled';             Val = '0'; Type = 'REG_DWORD'; Label = 'Edge\HubsSidebarEnabled' },
        @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Edge';                   Name = 'StandaloneHubsSidebarEnabled';   Val = '0'; Type = 'REG_DWORD'; Label = 'Edge\StandaloneHubsSidebarEnabled' },
        @{ Path = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\UserProfileEngagement'; Name = 'ScoobeSystemSettingEnabled'; Val = '0'; Type = 'REG_DWORD'; Label = 'UserProfileEngagement\ScoobeSystemSettingEnabled' }
    )
    if ($sync.IsWin11) {
        $hklmPolicies += @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests'; Val = '0'; Type = 'REG_DWORD'; Label = 'Dsh\AllowNewsAndInterests (Win11 Widgets)' }
    } else {
        $hklmPolicies += @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds'; Name = 'EnableFeeds'; Val = '0'; Type = 'REG_DWORD'; Label = 'Windows Feeds\EnableFeeds (Win10 Feeds)' }
    }

    # Политики запрета сохранения паролей и карт в Chrome / Edge (для школьных и общих ПК)
    $browserNoPassPolicies = @(
        @{ Path = 'HKLM\SOFTWARE\Policies\Google\Chrome'; Name = 'PasswordManagerEnabled';    Val = '0'; Type = 'REG_DWORD' },
        @{ Path = 'HKLM\SOFTWARE\Policies\Google\Chrome'; Name = 'AutofillCreditCardEnabled'; Val = '0'; Type = 'REG_DWORD' },
        @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Edge'; Name = 'PasswordManagerEnabled';    Val = '0'; Type = 'REG_DWORD' },
        @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Edge'; Name = 'AutofillCreditCardEnabled'; Val = '0'; Type = 'REG_DWORD' }
    )

    $bloatPatterns = @(
        'Clipchamp.Clipchamp',
        'Microsoft.BingNews',
        'Microsoft.BingSearch',
        'Microsoft.BingWeather',
        'Microsoft.Copilot',
        'Microsoft.Getstarted',
        'Microsoft.MicrosoftOfficeHub',
        'Microsoft.MicrosoftSolitaireCollection',
        'Microsoft.People',
        'Microsoft.Todos',
        'Microsoft.WindowsFeedbackHub',
        'Microsoft.ZuneVideo',
        'MicrosoftTeams',
        'MSTeams'
    )

    function Get-ProfileDebloatSpecs([string]$RegRoot) {
        $list = [System.Collections.Generic.List[object]]::new()
        $list.Add(@{ Path = "$RegRoot\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications"; Name = 'GlobalUserDisabled';         Val = '1'; Type = 'REG_DWORD' })
        $list.Add(@{ Path = "$RegRoot\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo";              Name = 'Enabled';                    Val = '0'; Type = 'REG_DWORD' })
        $list.Add(@{ Path = "$RegRoot\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement";        Name = 'ScoobeSystemSettingEnabled'; Val = '0'; Type = 'REG_DWORD' })
        $cdm = "$RegRoot\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
        foreach ($k in @('ContentDeliveryAllowed','OemPreInstalledAppsEnabled','PreInstalledAppsEnabled','PreInstalledAppsEverEnabled','SilentInstalledAppsEnabled','SubscribedContent-338388Enabled','SubscribedContent-338389Enabled','SubscribedContent-353698Enabled','SystemPaneSuggestionsEnabled')) {
            $list.Add(@{ Path = $cdm; Name = $k; Val = '0'; Type = 'REG_DWORD' })
        }
        if ($sync.IsWin11) {
            $list.Add(@{ Path = "$RegRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name = 'TaskbarDa';         Val = '0'; Type = 'REG_DWORD' })
            $list.Add(@{ Path = "$RegRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"; Name = 'ShowCopilotButton'; Val = '0'; Type = 'REG_DWORD' })
        }
        return ,$list.ToArray()
    }


    function Get-DefaultWindowsImages {
        $wallDir   = Join-Path $sync.SysRoot 'Web\Wallpaper\Windows'
        $screenDir = Join-Path $sync.SysRoot 'Web\Screen'

        $wallPath = Join-Path $wallDir 'img0.jpg'
        if (-not (Test-Path -LiteralPath $wallPath)) {
            $cand = Get-ChildItem -LiteralPath $wallDir -Filter 'img0.*' -File -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($cand) { $wallPath = $cand.FullName }
        }

        $lockPath = Join-Path $screenDir 'img100.jpg'
        if (-not (Test-Path -LiteralPath $lockPath)) {
            $candL = Get-ChildItem -LiteralPath $screenDir -Filter 'img100.*' -File -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($candL) { $lockPath = $candL.FullName } else { $lockPath = $wallPath }
        }

        return @{ Desktop = $wallPath; LockScreen = $lockPath }
    }

    function Get-OrderedSelectedKbdSpecs {
        $byId = @{}
        foreach ($c in $sync.KbdCatalog) { $byId[$c.Id] = $c }

        $selIds = [System.Collections.Generic.List[string]]::new()
        $defId  = "$($sync.KbdDefault)".Trim().ToLower()
        if ($defId -and $byId.ContainsKey($defId)) { $selIds.Add($defId) }
        foreach ($id in @($sync.KbdLayouts)) {
            $lid = "$id".Trim().ToLower()
            if ($lid -and $byId.ContainsKey($lid) -and (-not $selIds.Contains($lid))) {
                $selIds.Add($lid)
            }
        }
        if ($selIds.Count -eq 0) { $selIds.Add('en-us') }

        $specs = [System.Collections.Generic.List[object]]::new()
        foreach ($id in $selIds) { $specs.Add($byId[$id]) }
        return ,$specs.ToArray()
    }

    function Set-PreloadKeyboardLayouts {
        param([string]$RegRoot, [object[]]$OrderedSpecs, [bool]$ReplaceOthers)
        $preloadReg = "$RegRoot\Keyboard Layout\Preload"
        $subReg     = "$RegRoot\Keyboard Layout\Substitutes"
        $defKlid    = $OrderedSpecs[0].Klid

        $null = Ensure-RegKey $preloadReg

        # Собираем подмены из Substitutes (и очищаем конфликтующие при ReplaceOthers)
        $skipBaseKlids = @{}
        $subNames = Get-RegValueNames $subReg
        foreach ($vn in $subNames) {
            $sv = "$(Get-RegValueRaw $subReg $vn)"
            foreach ($sp in $OrderedSpecs) {
                if ($sv -ieq $sp.Klid) { $skipBaseKlids[$vn.ToLower()] = $true }
            }
            if ($ReplaceOthers) {
                $null = Remove-RegVal $subReg $vn
            }
        }

        $existingOrdered = [System.Collections.Generic.List[string]]::new()
        $numNames = @(Get-RegValueNames $preloadReg | Where-Object { $_ -match '^\d+$' } | Sort-Object { [int]$_ })
        foreach ($vn in $numNames) {
            $val = "$(Get-RegValueRaw $preloadReg $vn)".Trim()
            if ($val) { $existingOrdered.Add($val) }
        }
        foreach ($vn in $numNames) {
            $null = Remove-RegVal $preloadReg $vn
        }

        $finalList = [System.Collections.Generic.List[string]]::new()
        foreach ($sp in $OrderedSpecs) {
            $dup = $false
            foreach ($x in $finalList) { if ($x -ieq $sp.Klid) { $dup = $true; break } }
            if (-not $dup) { $finalList.Add($sp.Klid) }
        }
        if (-not $ReplaceOthers) {
            foreach ($code in $existingOrdered) {
                if (-not $code) { continue }
                if ($skipBaseKlids.ContainsKey($code.ToLower())) { continue }
                $dup = $false
                foreach ($x in $finalList) { if ($x -ieq $code) { $dup = $true; break } }
                if (-not $dup) { $finalList.Add($code) }
            }
        }

        $n = 1
        foreach ($code in $finalList) {
            $null = Set-RegVal $preloadReg "$n" $code 'REG_SZ'
            $n++
        }
        return (Test-RegVal $preloadReg '1' $defKlid)
    }

    function Set-ProfileKeyboardLayouts {
        param([string]$RegRoot, [object[]]$OrderedSpecs, [bool]$ReplaceOthers, [bool]$IsActiveCurrentUser)
        $defSpec = $OrderedSpecs[0]
        $fails   = [System.Collections.Generic.List[string]]::new()

        # Группируем выбранные раскладки по Language Tag (сохраняя порядок: тег по умолчанию — первый)
        $orderedTags = [System.Collections.Generic.List[string]]::new()
        $tipsByTag   = @{}
        foreach ($sp in $OrderedSpecs) {
            if (-not $tipsByTag.ContainsKey($sp.Tag)) {
                $orderedTags.Add($sp.Tag)
                $tipsByTag[$sp.Tag] = [System.Collections.Generic.List[string]]::new()
            }
            if (-not $tipsByTag[$sp.Tag].Contains($sp.Tip)) {
                $tipsByTag[$sp.Tag].Add($sp.Tip)
            }
        }

        # 1. ПРАВИЛЬНЫЙ ПОРЯДОК: для текущего активного пользователя сначала применяем WinUserLanguageList API
        # (читаем чистый список до правок реестра, чтобы Windows сразу обновила трей и не перетёрла Preload позже)
        if ($IsActiveCurrentUser) {
            try {
                if (Get-Command Get-WinUserLanguageList -ErrorAction SilentlyContinue) {
                    $curList = Get-WinUserLanguageList -ErrorAction Stop
                    $newList = $null
                    foreach ($tg in $orderedTags) {
                        $tmpList = New-WinUserLanguageList -Language $tg
                        $langObj = $tmpList[0]
                        $langObj.InputMethodTips.Clear()
                        foreach ($st in $tipsByTag[$tg]) { $langObj.InputMethodTips.Add($st) }
                        if (-not $ReplaceOthers) {
                            $curMatch = $curList | Where-Object { $_.LanguageTag -ieq $tg } | Select-Object -First 1
                            if ($curMatch) {
                                foreach ($ct in $curMatch.InputMethodTips) {
                                    if ($langObj.InputMethodTips -notcontains $ct) { $langObj.InputMethodTips.Add($ct) }
                                }
                            }
                        }
                        if ($null -eq $newList) {
                            $newList = $tmpList
                        } else {
                            $newList.Add($langObj)
                        }
                    }
                    if (-not $ReplaceOthers) {
                        foreach ($cl in $curList) {
                            $already = $false
                            foreach ($tg in $orderedTags) { if ($cl.LanguageTag -ieq $tg) { $already = $true; break } }
                            if (-not $already) { $newList.Add($cl) }
                        }
                    }
                    if ($newList) {
                        Set-WinUserLanguageList -LanguageList $newList -Force -ErrorAction Stop
                    }
                }
                if (Get-Command Set-WinDefaultInputMethodOverride -ErrorAction SilentlyContinue) {
                    Set-WinDefaultInputMethodOverride -InputTip $defSpec.Tip -ErrorAction Stop
                }
            } catch {}
        }

        # 2. Keyboard Layout\Preload (ставит выбранные KLID первыми, раскладка по умолчанию = 1)
        if (-not (Set-PreloadKeyboardLayouts -RegRoot $RegRoot -OrderedSpecs $OrderedSpecs -ReplaceOthers $ReplaceOthers)) {
            $fails.Add('Preload')
        }

        # 3. Modern Windows 10/11 User Profile\Languages + per-tag subkeys + InputMethodOverride
        $upReg = "$RegRoot\Control Panel\International\User Profile"
        $null  = Ensure-RegKey $upReg

        $existingLangs = @()
        if (-not $ReplaceOthers) {
            $rawL = Get-RegValueRaw $upReg 'Languages'
            if ($rawL) { $existingLangs = @($rawL) }
        }

        $newLangs = [System.Collections.Generic.List[string]]::new()
        foreach ($tg in $orderedTags) { $newLangs.Add($tg) }
        if (-not $ReplaceOthers) {
            foreach ($lg in $existingLangs) {
                $lgClean = "$lg".Trim()
                if (-not $lgClean) { continue }
                $dup = $false
                foreach ($ex in $newLangs) { if ($ex -ieq $lgClean) { $dup = $true; break } }
                if (-not $dup) { $newLangs.Add($lgClean) }
            }
        }
        if (-not (Set-RegVal $upReg 'Languages' $newLangs.ToArray() 'REG_MULTI_SZ')) {
            $fails.Add('Languages')
        }

        # В режиме «Только выбранные» удаляем старые подключи невыбранных языков (напр. de-DE, ru-RU)
        if ($ReplaceOthers) {
            foreach ($subLang in (Get-RegSubKeyNames $upReg)) {
                if ($subLang -match '^[a-zA-Z]{2,3}(-[a-zA-Z0-9]+)+$') {
                    $keepTag = $false
                    foreach ($tg in $orderedTags) { if ($tg -ieq $subLang) { $keepTag = $true; break } }
                    if (-not $keepTag) {
                        $null = Remove-RegSubKey $upReg $subLang
                    }
                }
            }
        }

        # Подключи для каждого выбранного Language Tag (напр. lv-LV, en-US, ru-RU)
        foreach ($tg in $orderedTags) {
            $tgReg = "$upReg\$tg"
            $null  = Ensure-RegKey $tgReg

            $selTips   = $tipsByTag[$tg]
            $otherTips = [System.Collections.Generic.List[string]]::new()
            foreach ($vn in (Get-RegValueNames $tgReg)) {
                if ($vn -match '^[0-9A-Fa-f]{4}:[0-9A-Fa-f]{8}$') {
                    $inSel = $false
                    foreach ($st in $selTips) { if ($st -ieq $vn) { $inSel = $true; break } }
                    if (-not $inSel) { $otherTips.Add($vn) }
                }
            }

            if ($ReplaceOthers) {
                foreach ($ot in $otherTips) {
                    $null = Remove-RegVal $tgReg $ot
                }
            }

            $ord = 1
            foreach ($st in $selTips) {
                $null = Set-RegVal $tgReg $st "$ord" 'REG_DWORD'
                $ord++
            }
            if (-not $ReplaceOthers) {
                foreach ($ot in $otherTips) {
                    $null = Set-RegVal $tgReg $ot "$ord" 'REG_DWORD'
                    $ord++
                }
            }
        }
        if (-not (Test-RegVal "$upReg\$($defSpec.Tag)" $defSpec.Tip '1')) {
            $fails.Add($defSpec.Tag)
        }

        # InputMethodOverride = раскладка по умолчанию
        $null = Set-RegVal $upReg 'InputMethodOverride' $defSpec.Tip 'REG_SZ'
        if (-not (Test-RegVal $upReg 'InputMethodOverride' $defSpec.Tip)) {
            $fails.Add('InputMethodOverride')
        }

        return @{ Ok = ($fails.Count -eq 0); Failed = ($fails -join ', ') }
    }

    function Get-ProfileVisualSpecs([string]$RegRoot) {
        return @(
            @{ Path = "$RegRoot\Control Panel\Desktop";                                              Name = 'DragFullWindows';     Val = '0';   Type = 'REG_SZ' },
            @{ Path = "$RegRoot\Control Panel\Desktop";                                              Name = 'MenuShowDelay';       Val = '200'; Type = 'REG_SZ' },
            @{ Path = "$RegRoot\Control Panel\Desktop\WindowMetrics";                                Name = 'MinAnimate';          Val = '0';   Type = 'REG_SZ' },
            @{ Path = "$RegRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced";        Name = 'ListviewAlphaSelect'; Val = '0';   Type = 'REG_DWORD' },
            @{ Path = "$RegRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced";        Name = 'ListviewShadow';      Val = '0';   Type = 'REG_DWORD' },
            @{ Path = "$RegRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced";        Name = 'TaskbarAnimations';   Val = '0';   Type = 'REG_DWORD' },
            @{ Path = "$RegRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects";   Name = 'VisualFXSetting';     Val = '3';   Type = 'REG_DWORD' },
            @{ Path = "$RegRoot\Software\Microsoft\Windows\DWM";                                     Name = 'EnableAeroPeek';      Val = '0';   Type = 'REG_DWORD' }
        )
    }

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        # Информационная шапка в начале каждого запуска
        Write-Log ([string]::Format((Get-Tr 'LogHeader'), $sync.AppVersion, $sync.PCName, $sync.OSShortName, $sync.OSBuild, $sync.SysDrive, $sync.FreeGBStart))

        # ================= РЕЖИМ АУДИТА ПК (ТОЛЬКО ЧТЕНИЕ) =================
        if ($sync.IsAuditMode) {
            $sync.StatusKey  = 'StAuditRun'
            $sync.StatusArgs = @()
            $sync.Progress   = 10
            Write-Log (Get-Tr 'LogAuditStart')

            # 1. Проверка HKLM политик
            $polOk = 0
            $polMissing = [System.Collections.Generic.List[string]]::new()
            foreach ($p in $hklmPolicies) {
                if (Test-RegVal $p.Path $p.Name $p.Val) { $polOk++ } else { $polMissing.Add($p.Label) }
            }
            Write-Log ([string]::Format((Get-Tr 'LogAuditPol'), $sync.OSShortName, $polOk, $hklmPolicies.Count))
            foreach ($m in $polMissing) {
                Write-Log ([string]::Format((Get-Tr 'LogAuditPolMiss'), $m))
            }
            $sync.Progress = 25

            # 2. Гибернация
            $hiberFile = Join-Path "$($sync.SysDrive)\" 'hiberfil.sys'
            if (Test-Path -LiteralPath $hiberFile -ErrorAction SilentlyContinue) {
                $hSize = [math]::Round(((Get-Item -LiteralPath $hiberFile -Force -ErrorAction SilentlyContinue).Length / 1GB), 2)
                Write-Log ([string]::Format((Get-Tr 'LogAuditHiberOn'), $hSize))
            } else {
                Write-Log (Get-Tr 'LogAuditHiberOff')
            }

            # 3. Provisioned UWP-пакеты
            $provFound = @()
            try {
                $provFound = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $bloatPatterns -contains $_.DisplayName })
            } catch {}
            Write-Log ([string]::Format((Get-Tr 'LogAuditProv'), $provFound.Count))
            if ($provFound.Count -gt 0) {
                $namesStr = ($provFound | ForEach-Object { $_.DisplayName }) -join ', '
                Write-Log "  -> $namesStr"
            }
            $sync.Progress = 45

            # 3b. Проверка политик экрана блокировки и раскладки экрана входа (.DEFAULT)
            $auditImgs = Get-DefaultWindowsImages
            $auditWallChecks = @(
                @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization'; Name = 'NoChangingLockScreen';            Val = '1' },
                @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization'; Name = 'NoLockScreenSlideshow';           Val = '1' },
                @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization'; Name = 'LockScreenImage';                 Val = $auditImgs.LockScreen },
                @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization'; Name = 'LockScreenOverlaysDisabled';      Val = '1' },
                @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent';    Name = 'DisableWindowsSpotlightFeatures'; Val = '1' },
                @{ Path = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'; Name = 'LockScreenImageStatus';  Val = '1' },
                @{ Path = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'; Name = 'LockScreenImagePath';    Val = $auditImgs.LockScreen },
                @{ Path = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'; Name = 'LockScreenImageUrl';     Val = $auditImgs.LockScreen }
            )
            $awOk = 0
            foreach ($aw in $auditWallChecks) { if (Test-RegVal $aw.Path $aw.Name $aw.Val) { $awOk++ } }
            $defKbdCode = "$(Get-RegValueRaw 'HKU\.DEFAULT\Keyboard Layout\Preload' '1')".Trim()
            if (-not $defKbdCode) { $defKbdCode = '—' }
            Write-Log ([string]::Format((Get-Tr 'LogAuditWallKbd'), $awOk, $defKbdCode))

            # 3c. Железо, статус OneDrive, запрет паролей и учёт неактивных профилей (>180 дн.)
            $hwInfo = Get-HardwareSummaryFast
            Write-Log ([string]::Format((Get-Tr 'LogAuditHw'), $hwInfo.CPU, $hwInfo.RAM_GB, $hwInfo.DiskModel, $hwInfo.DiskHealth))

            $profData = Get-TargetUserProfiles
            $profiles = $profData.Profiles
            $odPolOk  = 0
            if (Test-RegVal 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC' '1') { $odPolOk++ }
            if (Test-RegVal 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSync' '1')     { $odPolOk++ }
            $odTaskCnt = Get-OneDriveTasksCountFast
            $odProfInst = 0
            foreach ($prCheck in $profiles) {
                if ([System.IO.File]::Exists((Join-Path $prCheck.FullName 'AppData\Local\Microsoft\OneDrive\OneDrive.exe'))) { $odProfInst++ }
            }
            Write-Log ([string]::Format((Get-Tr 'LogAuditOneDrive'), $odPolOk, $odTaskCnt, $odProfInst))

            $npOk = 0
            foreach ($np in $browserNoPassPolicies) { if (Test-RegVal $np.Path $np.Name $np.Val) { $npOk++ } }
            Write-Log ([string]::Format((Get-Tr 'LogAuditNoPass'), $npOk))

            $staleList  = @(Get-StaleProfileCandidates $sync.StaleDays)
            $staleBytes = [long]0
            foreach ($stP in $staleList) {
                if (Test-Cancelled) { return }
                $staleBytes += Get-DirSizeBytesFast $stP.FullName
            }
            $staleGB = [math]::Round(($staleBytes / 1GB), 2)
            Write-Log ([string]::Format((Get-Tr 'LogAuditStale'), $staleList.Count, $staleGB))
            if ($staleList.Count -gt 0) {
                $stNames = ($staleList | ForEach-Object {
                    $dtStr = if ($_.LastUsed) { $_.LastUsed.ToString('yyyy-MM-dd') } else { '?' }
                    "$($_.Name) ($dtStr)"
                }) -join ', '
                Write-Log "  -> $stNames"
            }

            # 4. Проверка профилей (без записи!)
            $sync.ProfilesTotal = $profiles.Count
            $sync.ProfilesDone  = 0
            Write-Log ([string]::Format((Get-Tr 'LogAuditProfHead'), $profiles.Count))

            $idx = 0
            foreach ($profile in $profiles) {
                if (Test-Cancelled) { return }
                $idx++
                $hive = Mount-ProfileHive -Profile $profile -SidByPath $profData.SidByPath
                if (-not $hive) {
                    Write-Log ([string]::Format((Get-Tr 'LogAuditProfLock'), $profile.Name))
                } else {
                    try {
                        $dSpecs = Get-ProfileDebloatSpecs $hive.Root
                        $dTotal = $dSpecs.Count + $(if ($sync.IsWin11) { 1 } else { 0 })
                        $dOk    = 0
                        foreach ($s in $dSpecs) {
                            if (Test-RegVal $s.Path $s.Name $s.Val) { $dOk++ }
                        }
                        if ($sync.IsWin11 -and (Test-Win11ClassicMenu $hive.Root)) { $dOk++ }

                        $vSpecs = Get-ProfileVisualSpecs $hive.Root
                        $vOk    = 0
                        foreach ($v in $vSpecs) {
                            if (Test-RegVal $v.Path $v.Name $v.Val) { $vOk++ }
                        }

                        $runBadNames = [System.Collections.Generic.List[string]]::new()
                        foreach ($vName in (Get-RegValueNames "$($hive.Root)\Software\Microsoft\Windows\CurrentVersion\Run")) {
                            if ($vName -match 'OneDrive|Teams|MicrosoftEdgeAutoLaunch') { $runBadNames.Add($vName) }
                        }
                        $runSummary = if ($runBadNames.Count -gt 0) { "$($runBadNames.Count) ($($runBadNames -join ', '))" } else { '0' }

                        Write-Log ([string]::Format((Get-Tr 'LogAuditProfItem'), $profile.Name, $dOk, $dTotal, $vOk, $runSummary))
                    } finally {
                        Dismount-ProfileHive $hive
                    }
                }
                $sync.ProfilesDone = $idx
                $sync.Progress = 45 + [int](45 * ($idx / [math]::Max(1, $profiles.Count)))
            }

            # 5. Кэш WU и спулер печати
            $wuPath  = Join-Path $sync.SysRoot 'SoftwareDistribution\Download'
            $wuBytes = Get-DirSizeBytesFast $wuPath
            $wuMB    = if ($wuBytes -gt 0) { [math]::Round(($wuBytes / 1MB), 1) } else { 0 }
            $spoolPath = Join-Path $sync.SysRoot 'System32\spool\PRINTERS'
            $spoolCnt  = 0
            if (Test-Path -LiteralPath $spoolPath) {
                $spoolCnt = @(Get-ChildItem -LiteralPath $spoolPath -File -Force -ErrorAction SilentlyContinue).Count
            }
            Write-Log ([string]::Format((Get-Tr 'LogAuditDisk'), $wuMB, $spoolCnt))
            Write-Log (Get-Tr 'LogAuditEnd')

            $sw.Stop()
            $sync.ElapsedSec = [int]$sw.Elapsed.TotalSeconds
            $nowDt = Get-Date
            $sync.InvRecord = @{
                Date              = $nowDt.ToString('yyyy-MM-dd')
                Time              = $nowDt.ToString('HH:mm:ss')
                Mode              = 'Audit'
                PCName            = $sync.PCName
                OS                = $sync.OSShortName
                Build             = $sync.OSBuild
                CPU               = $hwInfo.CPU
                RAM_GB            = $hwInfo.RAM_GB
                DiskModel         = $hwInfo.DiskModel
                DiskHealth        = $hwInfo.DiskHealth
                FreeBefore_GB     = $sync.FreeGBStart
                FreeAfter_GB      = $sync.FreeGBStart
                Freed_GB          = 0.0
                Policies          = "$polOk/$($hklmPolicies.Count)"
                OneDrivePolicy    = "$odPolOk/2"
                OneDriveTasks     = $odTaskCnt
                OneDriveProfiles  = $odProfInst
                BrowserNoPass     = "$npOk/4"
                StaleProfiles180d = $staleList.Count
                ProfilesTotal     = $profiles.Count
                Duration_Sec      = $sync.ElapsedSec
                Warnings          = $sync.RunWarnCount
                Errors            = $sync.RunErrCount
            }

            $sync.Progress      = 100
            $sync.StatusKey     = 'StAuditDone'
            $sync.StatusArgs    = @()
            $sync.AuditFinished = $true
            return
        }

        # ================= ОСНОВНОЙ РАБОЧИЙ ЦИКЛ =================
        $freeBefore = (Get-PSDrive -Name $sync.SysDriveLetter -ErrorAction SilentlyContinue).Free

        # --- ЭТАП 1: Точка восстановления + WinUtil + Политики HKLM + Provisioned UWP + Гибернация ---
        if ($sync.OptRestore -or $sync.OptWinUtil -or $sync.OptPolicies -or $sync.OptProvisioned -or $sync.OptRemoveOneDrive -or $sync.OptBrowserNoPass -or $sync.OptClassPower -or $sync.OptHiber) {
            $sync.Step1    = 'run'
            $sync.Progress = 3

            if ($sync.OptRestore) {
                $sync.StatusKey  = 'StRestore'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogRestoreStart')
                try {
                    $getLastRpSeq = {
                        try {
                            $rp = Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Sort-Object SequenceNumber | Select-Object -Last 1
                            if ($rp) { return [int]$rp.SequenceNumber }
                        } catch {}
                        return -1
                    }
                    $rpBefore = & $getLastRpSeq
                    $rpWarn   = $null
                    Enable-ComputerRestore -Drive "$($sync.SysDrive)\" -ErrorAction SilentlyContinue
                    Checkpoint-Computer -Description "AutoDebloaterUI v$($sync.AppVersion)" -RestorePointType 'MODIFY_SETTINGS' -WarningVariable rpWarn -WarningAction SilentlyContinue -ErrorAction Stop
                    $rpAfter  = & $getLastRpSeq
                    if (($rpBefore -ge 0 -and $rpAfter -gt $rpBefore) -or ($rpBefore -lt 0 -and (-not $rpWarn))) {
                        Write-Log (Get-Tr 'LogRestoreOk')
                    } else {
                        $wMsg = if ($rpWarn) { ($rpWarn | ForEach-Object { "$_" }) -join '; ' } else { '24-hour cooldown or System Restore disabled' }
                        Write-Log ([string]::Format((Get-Tr 'LogRestoreWarn'), $wMsg))
                    }
                } catch {
                    Write-Log ([string]::Format((Get-Tr 'LogRestoreWarn'), $_.Exception.Message))
                }
                $sync.Progress = 7
            }

            if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
            if ($sync.OptWinUtil) {
                $sync.StatusKey  = 'StStep1'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogWinCheckNet')

                $onlineWinUtilPath = Join-Path $sync.WorkDir 'winutil_online.ps1'
                $onlineOk = Get-OnlineWinUtilFile 'https://christitus.com/win' $onlineWinUtilPath
                if ($sync.OptProfiles -or $sync.OptRemoveOneDrive) {
                    Stop-Process -Name OneDrive, OneDriveStandaloneUpdater, FileCoAuth -Force -ErrorAction SilentlyContinue
                }
                $winUtilToRun = $null
                if ($onlineOk) {
                    $winUtilToRun = $onlineWinUtilPath
                } elseif ($sync.HasLocalWinUtil) {
                    Write-Log (Get-Tr 'LogWinOffline')
                    $winUtilToRun = $sync.LocalWinUtilPath
                }

                if ($winUtilToRun) {
                    $effectiveCfg = $sync.CfgPath
                    if ($sync.HasConfig -and $sync.OptRemoveOneDrive) {
                        try {
                            $cfgRaw = Get-Content -LiteralPath $sync.CfgPath -Raw -Encoding UTF8 -ErrorAction Stop
                            $cfgArr = @($cfgRaw | ConvertFrom-Json)
                            if ($cfgArr -contains 'WPFTweaksRemoveOneDrive') {
                                $filteredArr = @($cfgArr | Where-Object { $_ -ne 'WPFTweaksRemoveOneDrive' })
                                $effPath     = Join-Path $sync.WorkDir 'config_effective.json'
                                [System.IO.File]::WriteAllText($effPath, ($filteredArr | ConvertTo-Json -Depth 3), [System.Text.UTF8Encoding]::new($false))
                                $effectiveCfg = $effPath
                                Write-Log (Get-Tr 'LogWinCfgFilter')
                            }
                        } catch {}
                    }
                    if ($sync.HasConfig) {
                        Write-Log (Get-Tr 'LogWinAuto')
                        $cmdArg = "-NoProfile -ExecutionPolicy Bypass -File `"$winUtilToRun`" -Config `"$effectiveCfg`""
                        $wuExit = Invoke-ExternalLogged -ExePath 'powershell.exe' -Arguments $cmdArg
                        if ($wuExit -eq 0) {
                            Write-Log (Get-Tr 'LogWinDoneOk')
                        } elseif (-not $sync.CancelRequested) {
                            Write-Log ([string]::Format((Get-Tr 'LogWinDoneWarn'), $wuExit))
                        }
                    } elseif ($sync.IsSilent) {
                        Write-Log (Get-Tr 'LogWinSilentStd')
                        $cmdArg = "-NoProfile -ExecutionPolicy Bypass -File `"$winUtilToRun`" -Preset Standard"
                        $wuExit = Invoke-ExternalLogged -ExePath 'powershell.exe' -Arguments $cmdArg
                        if ($wuExit -eq 0) {
                            Write-Log (Get-Tr 'LogWinDoneOk')
                        } elseif (-not $sync.CancelRequested) {
                            Write-Log ([string]::Format((Get-Tr 'LogWinDoneWarn'), $wuExit))
                        }
                    } else {
                        Write-Log (Get-Tr 'LogWinInter')
                        $proc = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$winUtilToRun`"" -PassThru
                        $sync.ActiveProc = $proc
                        try { $proc.WaitForExit() } finally { $sync.ActiveProc = $null }
                    }
                } else {
                    Write-Log (Get-Tr 'LogWinNoNet')
                }
                $sync.Progress = 16
            }

            if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
            if ($sync.OptPolicies) {
                $sync.StatusKey  = 'StPolicies'
                $sync.StatusArgs = @()
                Write-Log ([string]::Format((Get-Tr 'LogPolStart'), $sync.OSShortName))
                $polWritten  = 0
                $polVerified = 0
                foreach ($p in $hklmPolicies) {
                    if (Set-RegVal $p.Path $p.Name $p.Val $p.Type) { $polWritten++ }
                    if (Test-RegVal $p.Path $p.Name $p.Val) { $polVerified++ }
                }
                if ($polVerified -eq $hklmPolicies.Count) {
                    Write-Log ([string]::Format((Get-Tr 'LogPolOk'), $polWritten, $hklmPolicies.Count, $polVerified))
                } else {
                    Write-Log ([string]::Format((Get-Tr 'LogPolWarn'), $polWritten, $hklmPolicies.Count, $polVerified))
                }
                $sync.Progress = 20
            }

            if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
            if ($sync.OptProvisioned) {
                $sync.StatusKey  = 'StProvisioned'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogProvStart')
                $provRemoved = 0
                $appxRemoved = 0
                try {
                    $pkgs = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $bloatPatterns -contains $_.DisplayName })
                    foreach ($pkg in $pkgs) {
                        if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
                        try {
                            Remove-AppxProvisionedPackage -Online -PackageName $pkg.PackageName -ErrorAction Stop | Out-Null
                            $provRemoved++
                            Write-Log ([string]::Format((Get-Tr 'LogProvRem'), $pkg.DisplayName))
                        } catch {}
                    }
                } catch {}
                try {
                    $userPkgs = @(Get-AppxPackage -AllUsers -ErrorAction SilentlyContinue | Where-Object { $bloatPatterns -contains $_.Name })
                    foreach ($upkg in $userPkgs) {
                        if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
                        try {
                            Remove-AppxPackage -Package $upkg.PackageFullName -AllUsers -ErrorAction Stop | Out-Null
                            $appxRemoved++
                        } catch {}
                    }
                } catch {}
                Write-Log ([string]::Format((Get-Tr 'LogProvDone'), $provRemoved, $appxRemoved))
                $sync.Progress = 21
            }

            if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
            if ($sync.OptRemoveOneDrive) {
                $sync.StatusKey  = 'StOneDrive'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogODStart')

                # 1. Завершение всех процессов OneDrive
                Stop-Process -Name OneDrive, OneDriveStandaloneUpdater, FileCoAuth -Force -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 400

                # 2. Молниеносное удаление всех задач OneDrive через нативный COM Schedule.Service
                $odTasksRemoved = Remove-OneDriveTasksFast
                if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
                Write-Log ([string]::Format((Get-Tr 'LogODTasks'), $odTasksRemoved))

                # 3. Штатный деинсталлятор OneDriveSetup.exe по всем реальным путям (SysWOW64 / System32 / Program Files)
                $setupCands = [System.Collections.Generic.List[string]]::new()
                $rawCands = @(
                    (Join-Path $sync.SysRoot 'SysWOW64\OneDriveSetup.exe'),
                    (Join-Path $sync.SysRoot 'System32\OneDriveSetup.exe')
                )
                if ($env:ProgramFiles)        { $rawCands += (Join-Path $env:ProgramFiles 'Microsoft OneDrive\OneDriveSetup.exe') }
                if (${env:ProgramFiles(x86)}) { $rawCands += (Join-Path ${env:ProgramFiles(x86)} 'Microsoft OneDrive\OneDriveSetup.exe') }
                foreach ($cand in $rawCands) {
                    if ($cand -and [System.IO.File]::Exists($cand)) {
                        $dup = $false
                        foreach ($ex in $setupCands) { if ($ex -ieq $cand) { $dup = $true; break } }
                        if (-not $dup) { $setupCands.Add($cand) }
                    }
                }
                foreach ($odExe in $setupCands) {
                    if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
                    $null = Invoke-SilentProcWait -ExePath $odExe -Arguments '/uninstall' -TimeoutSec 60
                    if ($odExe -like '*Program Files*') {
                        if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
                        $null = Invoke-SilentProcWait -ExePath $odExe -Arguments '/uninstall /allusers' -TimeoutSec 60
                    }
                    Write-Log ([string]::Format((Get-Tr 'LogODUninst'), $odExe))
                }

                # Повторно добиваем процессы на случай перезапуска после деинсталлятора
                Stop-Process -Name OneDrive, OneDriveStandaloneUpdater, FileCoAuth -Force -ErrorAction SilentlyContinue

                # 4. Очистка системных веток автозагрузки (HKLM + WOW6432Node + служебные S-1-5-19/20)
                $sysRunRemoved = 0
                foreach ($rk in @(
                    'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Run',
                    'HKLM\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run',
                    'HKU\S-1-5-19\Software\Microsoft\Windows\CurrentVersion\Run',
                    'HKU\S-1-5-20\Software\Microsoft\Windows\CurrentVersion\Run'
                )) {
                    foreach ($vn in (Get-RegValueNames $rk)) {
                        $vData = "$(Get-RegValueRaw $rk $vn)"
                        if ($vn -match 'OneDrive' -or $vData -match 'OneDrive') {
                            if (Remove-RegVal $rk $vn) { $sysRunRemoved++ }
                        }
                    }
                }

                # 5. Закрепление машинной политики запрета OneDrive в HKLM + [VERIFIED]
                $odPolPath = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OneDrive'
                $null = Set-RegVal $odPolPath 'DisableFileSyncNGSC' '1' 'REG_DWORD'
                $null = Set-RegVal $odPolPath 'DisableFileSync'     '1' 'REG_DWORD'
                $odPolVer = 0
                if (Test-RegVal $odPolPath 'DisableFileSyncNGSC' '1') { $odPolVer++ }
                if (Test-RegVal $odPolPath 'DisableFileSync'     '1') { $odPolVer++ }

                # 6. Скрытие значка OneDrive в левой панели Проводника (если CLSID существует)
                foreach ($clsidPath in @(
                    'HKLM\SOFTWARE\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}',
                    'HKLM\SOFTWARE\Classes\WOW6432Node\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}'
                )) {
                    if (Test-RegKeyExists $clsidPath) {
                        $null = Set-RegVal $clsidPath 'System.IsPinnedToNameSpaceTree' '0' 'REG_DWORD'
                    }
                }

                if ($odPolVer -eq 2) {
                    Write-Log ([string]::Format((Get-Tr 'LogODPolOk'), $odPolVer, $sysRunRemoved))
                } else {
                    Write-Log ([string]::Format((Get-Tr 'LogODPolWarn'), $odPolVer, $sysRunRemoved))
                }
                $sync.Progress = 23
            }

            if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
            if ($sync.OptBrowserNoPass) {
                $sync.StatusKey  = 'StBrowserNoPass'
                $sync.StatusArgs = @()
                $npVer = 0
                foreach ($np in $browserNoPassPolicies) {
                    $null = Set-RegVal $np.Path $np.Name $np.Val $np.Type
                    if (Test-RegVal $np.Path $np.Name $np.Val) { $npVer++ }
                }
                if ($npVer -eq $browserNoPassPolicies.Count) {
                    Write-Log ([string]::Format((Get-Tr 'LogNoPassOk'), $npVer))
                } else {
                    Write-Log ([string]::Format((Get-Tr 'LogNoPassWarn'), $npVer))
                }
            }

            if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
            if ($sync.OptClassPower) {
                $sync.StatusKey  = 'StClassPower'
                $sync.StatusArgs = @()
                powercfg /change standby-timeout-ac 0 >$null 2>&1
                powercfg /change monitor-timeout-ac 60 >$null 2>&1
                powercfg /setacvalueindex SCHEME_CURRENT 2a737441-1930-4402-8d77-b2bebba308a3 48e6b7a6-50f5-4782-a5d4-53bb8f07e226 0 >$null 2>&1
                powercfg /setactive SCHEME_CURRENT >$null 2>&1
                Write-Log (Get-Tr 'LogClassPowerOk')
            }

            if (Test-Cancelled) { $sync.Step1 = 'cancel'; return }
            if ($sync.OptHiber) {
                $sync.StatusKey  = 'StHiber'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogHiber')
                powercfg /h off >$null 2>&1
            }

            $sync.Step1    = 'done'
            $sync.Progress = 25
        } else {
            $sync.Step1    = 'skip'
            Write-Log (Get-Tr 'LogStep1Skip')
            $sync.Progress = 25
        }

        if (Test-Cancelled) { return }

        # --- ЭТАП 2: Профили (адаптивный деблоат Win 10/11, визуал, Temp, браузеры, проверка записи) ---
        if ($sync.OptProfiles -or $sync.OptVisuals -or $sync.OptStaleProfiles -or $sync.OptDefaultWallpaper -or $sync.OptKeyboard -or $sync.OptRemoveOneDrive -or $sync.OptBrowsers -or $sync.OptAppCaches -or $sync.OptHistory) {
            $sync.Step2      = 'run'
            $sync.StatusKey  = 'StStep2Scan'
            $sync.StatusArgs = @()

            if ($sync.OptBrowsers -or $sync.OptHistory) {
                Write-Log (Get-Tr 'LogCloseBr')
                Stop-Process -Name chrome, msedge, brave, opera, vivaldi, browser, firefox -Force -ErrorAction SilentlyContinue
            }
            if ($sync.OptProfiles -or $sync.OptRemoveOneDrive -or $sync.OptAppCaches) {
                Write-Log (Get-Tr 'LogStopApps')
                Stop-Process -Name OneDrive, OneDriveStandaloneUpdater, FileCoAuth, Teams, ms-teams, msedge -Force -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 500
            }

            # 2.0 Безопасное удаление давно неиспользуемых профилей (>180 дней) до обхода профилей
            if ($sync.OptStaleProfiles) {
                if (Test-Cancelled) { $sync.Step2 = 'cancel'; return }
                $sync.StatusKey  = 'StStaleClean'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogStaleStart')
                $staleCands    = @(Get-StaleProfileCandidates $sync.StaleDays)
                $staleDeleted  = 0
                $staleFreedB   = [long]0
                foreach ($sc in $staleCands) {
                    if (Test-Cancelled) { $sync.Step2 = 'cancel'; return }
                    try {
                        $szB = Get-DirSizeBytesFast $sc.FullName
                        $wmiP = Get-WmiObject -Class Win32_UserProfile -Filter "SID='$($sc.SID)'" -ErrorAction Stop | Select-Object -First 1
                        if ($wmiP -and (-not $wmiP.Special) -and (-not $wmiP.Loaded)) {
                            $wmiP.Delete()
                            $staleDeleted++
                            $staleFreedB += $szB
                            $scDt = if ($sc.LastUsed) { $sc.LastUsed.ToString('yyyy-MM-dd') } else { '?' }
                            Write-Log ([string]::Format((Get-Tr 'LogStaleDel'), $sc.Name, $scDt, [math]::Round(($szB / 1MB), 1)))
                        }
                    } catch {
                        Write-Log ([string]::Format((Get-Tr 'LogStaleSkip'), $sc.Name, $_.Exception.Message))
                    }
                }
                Write-Log ([string]::Format((Get-Tr 'LogStaleDone'), $staleDeleted, [math]::Round(($staleFreedB / 1GB), 2)))
            }

            $currentUserSid = ''
            try { $currentUserSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value } catch {}

            $defaultImgs = $null
            if ($sync.OptDefaultWallpaper) {
                $defaultImgs = Get-DefaultWindowsImages
                $wallSysSpecs = @(
                    @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization'; Name = 'NoChangingLockScreen';         Val = '1';                     Type = 'REG_DWORD' },
                    @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization'; Name = 'NoLockScreenSlideshow';        Val = '1';                     Type = 'REG_DWORD' },
                    @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization'; Name = 'LockScreenImage';              Val = $defaultImgs.LockScreen; Type = 'REG_SZ'    },
                    @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Personalization'; Name = 'LockScreenOverlaysDisabled';   Val = '1';                     Type = 'REG_DWORD' },
                    @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\CloudContent';    Name = 'DisableWindowsSpotlightFeatures'; Val = '1';                  Type = 'REG_DWORD' },
                    @{ Path = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'; Name = 'LockScreenImageStatus'; Val = '1';                   Type = 'REG_DWORD' },
                    @{ Path = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'; Name = 'LockScreenImagePath';   Val = $defaultImgs.LockScreen; Type = 'REG_SZ'  },
                    @{ Path = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\PersonalizationCSP'; Name = 'LockScreenImageUrl';    Val = $defaultImgs.LockScreen; Type = 'REG_SZ'  }
                )
                $wsW = 0; $wsV = 0
                foreach ($ws in $wallSysSpecs) {
                    if (Set-RegVal $ws.Path $ws.Name $ws.Val $ws.Type) { $wsW++ }
                    if (Test-RegVal $ws.Path $ws.Name $ws.Val) { $wsV++ }
                }
                if ($wsV -eq $wallSysSpecs.Count) {
                    Write-Log ([string]::Format((Get-Tr 'LogWallSysOk'), $wsW, $wallSysSpecs.Count, $wsV))
                } else {
                    Write-Log ([string]::Format((Get-Tr 'LogWallSysWarn'), $wsW, $wallSysSpecs.Count, $wsV))
                }
            }

            $kbdOrderedSpecs = $null
            $kbdSetLabel     = ''
            $kbdDefName      = ''
            if ($sync.OptKeyboard) {
                $kbdOrderedSpecs = Get-OrderedSelectedKbdSpecs
                $kbdDefSpec      = $kbdOrderedSpecs[0]
                $kbdDefName      = if ($sync.Lang -eq 'RU') { $kbdDefSpec.NameRU } else { $kbdDefSpec.NameEN }
                $kbdSetLabel     = ($kbdOrderedSpecs | ForEach-Object { $_.Short }) -join ', '
                if (Set-PreloadKeyboardLayouts -RegRoot 'HKU\.DEFAULT' -OrderedSpecs $kbdOrderedSpecs -ReplaceOthers ([bool]$sync.OptKbdReplace)) {
                    Write-Log ([string]::Format((Get-Tr 'LogKbdDefOk'), $kbdDefName, $kbdDefSpec.Klid))
                }
            }

            $profData       = Get-TargetUserProfiles
            $profiles       = $profData.Profiles
            $cacheSubDirs   = @('Cache', 'Code Cache', 'GPUCache', 'Service Worker\CacheStorage', 'Service Worker\ScriptCache')
            $historyFiles   = @('History', 'History-journal', 'Visited Links', 'Top Sites', 'Top Sites-journal', 'Media History', 'Media History-journal')
            $ffCacheSubDirs = @('cache2', 'startupCache', 'jumpListCache', 'thumbnails')

            $sync.ProfilesTotal = $profiles.Count
            $sync.ProfilesDone  = 0
            Write-Log ([string]::Format((Get-Tr 'LogProfCount'), $profiles.Count))

            $odProfBinsCleaned   = 0
            $odProfRunCleaned    = 0
            $appCacheDirsCleaned = 0
            $idx = 0
            foreach ($profile in $profiles) {
                if (Test-Cancelled) { $sync.Step2 = 'cancel'; return }
                $idx++
                $sync.StatusKey  = 'StStep2Prof'
                $sync.StatusArgs = @($profile.Name, $idx, $profiles.Count)

                # 2a. Очистка Temp, кэша и/или истории браузеров
                if ($sync.OptBrowsers -or $sync.OptHistory) {
                    Write-Log ([string]::Format((Get-Tr 'LogProfClean'), $profile.Name))

                    if ($sync.OptBrowsers) {
                        $userTemp = Join-Path $profile.FullName 'AppData\Local\Temp'
                        if (Test-Path -LiteralPath $userTemp) {
                            Clear-DirContentsFast $userTemp
                        }
                    }

                    $chromiumRoots = @(
                        (Join-Path $profile.FullName 'AppData\Local\Google\Chrome\User Data'),
                        (Join-Path $profile.FullName 'AppData\Local\Microsoft\Edge\User Data'),
                        (Join-Path $profile.FullName 'AppData\Local\BraveSoftware\Brave-Browser\User Data'),
                        (Join-Path $profile.FullName 'AppData\Local\Vivaldi\User Data'),
                        (Join-Path $profile.FullName 'AppData\Local\Yandex\YandexBrowser\User Data')
                    )
                    foreach ($bRoot in $chromiumRoots) {
                        if (-not (Test-Path -LiteralPath $bRoot)) { continue }
                        if ($sync.OptBrowsers) {
                            foreach ($rootCache in @('ShaderCache', 'GrShaderCache')) {
                                $rcPath = Join-Path $bRoot $rootCache
                                Remove-DirFast $rcPath
                            }
                        }
                        $bProfiles = Get-ChildItem -LiteralPath $bRoot -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' }
                        foreach ($bp in $bProfiles) {
                            if ($sync.OptBrowsers) {
                                foreach ($sub in $cacheSubDirs) {
                                    $target = Join-Path $bp.FullName $sub
                                    Remove-DirFast $target
                                }
                            }
                            if ($sync.OptHistory) {
                                foreach ($hFile in $historyFiles) {
                                    $hPath = Join-Path $bp.FullName $hFile
                                    if (Test-Path -LiteralPath $hPath) { Remove-Item -LiteralPath $hPath -Force -ErrorAction SilentlyContinue }
                                }
                            }
                        }
                    }

                    if ($sync.OptBrowsers) {
                        $operaCacheRoots = @(
                            (Join-Path $profile.FullName 'AppData\Local\Opera Software\Opera Stable'),
                            (Join-Path $profile.FullName 'AppData\Local\Opera Software\Opera GX Stable')
                        )
                        foreach ($oRoot in $operaCacheRoots) {
                            if (-not (Test-Path -LiteralPath $oRoot)) { continue }
                            $oTargets = @($oRoot)
                            $oDef = Join-Path $oRoot 'Default'
                            if (Test-Path -LiteralPath $oDef) { $oTargets += $oDef }
                            foreach ($ot in $oTargets) {
                                foreach ($sub in @('Cache', 'Code Cache', 'GPUCache', 'System Cache')) {
                                    $target = Join-Path $ot $sub
                                    Remove-DirFast $target
                                }
                            }
                        }

                        $ffRoot = Join-Path $profile.FullName 'AppData\Local\Mozilla\Firefox\Profiles'
                        if (Test-Path -LiteralPath $ffRoot) {
                            $ffProfiles = Get-ChildItem -LiteralPath $ffRoot -Directory -Force -ErrorAction SilentlyContinue
                            foreach ($ffp in $ffProfiles) {
                                foreach ($sub in $ffCacheSubDirs) {
                                    $target = Join-Path $ffp.FullName $sub
                                    Remove-DirFast $target
                                }
                            }
                        }
                    }

                    if ($sync.OptHistory) {
                        $operaHistRoots = @(
                            (Join-Path $profile.FullName 'AppData\Roaming\Opera Software\Opera Stable'),
                            (Join-Path $profile.FullName 'AppData\Roaming\Opera Software\Opera GX Stable')
                        )
                        foreach ($ohRoot in $operaHistRoots) {
                            if (-not (Test-Path -LiteralPath $ohRoot)) { continue }
                            $ohTargets = @($ohRoot)
                            $ohDef = Join-Path $ohRoot 'Default'
                            if (Test-Path -LiteralPath $ohDef) { $ohTargets += $ohDef }
                            foreach ($oht in $ohTargets) {
                                foreach ($hFile in $historyFiles) {
                                    $hPath = Join-Path $oht $hFile
                                    if (Test-Path -LiteralPath $hPath) { Remove-Item -LiteralPath $hPath -Force -ErrorAction SilentlyContinue }
                                }
                            }
                        }
                    }
                }

                # 2a-AppCaches. Безопасная очистка кэшей Microsoft Teams (Classic/New) и Office (учётки сохраняются!)
                if ($sync.OptAppCaches) {
                    $appCacheTargets = @(
                        (Join-Path $profile.FullName 'AppData\Roaming\Microsoft\Teams\Cache'),
                        (Join-Path $profile.FullName 'AppData\Roaming\Microsoft\Teams\Code Cache'),
                        (Join-Path $profile.FullName 'AppData\Roaming\Microsoft\Teams\GPUCache'),
                        (Join-Path $profile.FullName 'AppData\Roaming\Microsoft\Teams\blob_storage'),
                        (Join-Path $profile.FullName 'AppData\Roaming\Microsoft\Teams\tmp'),
                        (Join-Path $profile.FullName 'AppData\Local\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams\EBWebView\Default\Cache'),
                        (Join-Path $profile.FullName 'AppData\Local\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams\EBWebView\Default\Code Cache'),
                        (Join-Path $profile.FullName 'AppData\Local\Packages\MSTeams_8wekyb3d8bbwe\LocalCache\Microsoft\MSTeams\EBWebView\Default\GPUCache'),
                        (Join-Path $profile.FullName 'AppData\Local\Microsoft\Office\16.0\Wef')
                    )
                    foreach ($acDir in $appCacheTargets) {
                        if ([System.IO.Directory]::Exists($acDir)) {
                            Clear-DirContentsFast $acDir
                            $appCacheDirsCleaned++
                        }
                    }
                }

                # 2b-OD. Очистка бинарников клиента OneDrive в профиле (AppData\Local\Microsoft\OneDrive; личные файлы НЕ трогаются!)
                if ($sync.OptRemoveOneDrive) {
                    $odLocalBin = Join-Path $profile.FullName 'AppData\Local\Microsoft\OneDrive'
                    if ([System.IO.Directory]::Exists($odLocalBin)) {
                        Remove-DirFast $odLocalBin
                        $odProfBinsCleaned++
                    }
                }

                # 2b. Очистка кэша обоев профиля (если включён сброс обоев)
                if ($sync.OptDefaultWallpaper) {
                    $themesDir = Join-Path $profile.FullName 'AppData\Roaming\Microsoft\Windows\Themes'
                    if (Test-Path -LiteralPath $themesDir) {
                        $transcoded = Join-Path $themesDir 'TranscodedWallpaper'
                        if (Test-Path -LiteralPath $transcoded) { Remove-Item -LiteralPath $transcoded -Force -ErrorAction SilentlyContinue }
                        $cachedWall = Join-Path $themesDir 'CachedFiles'
                        if (Test-Path -LiteralPath $cachedWall) {
                            Clear-DirContentsFast $cachedWall
                        }
                    }
                }

                # 2c. Твики реестра профиля + обои + клавиатура + контрольная проверка чтения
                if ($sync.OptProfiles -or $sync.OptVisuals -or $sync.OptDefaultWallpaper -or $sync.OptKeyboard -or $sync.OptRemoveOneDrive) {
                    $hive = Mount-ProfileHive -Profile $profile -SidByPath $profData.SidByPath
                    if (-not $hive) {
                        Write-Log ([string]::Format((Get-Tr 'LogProfSkip'), $profile.Name))
                    } else {
                        try {
                            $isCurrentActive = ($currentUserSid -and ($hive.Root -ieq "HKU\$currentUserSid"))
                            $okCount       = 0
                            $verifiedCount = 0
                            $expectedCount = 0
                            $runCleaned    = 0
                            $failedNames   = [System.Collections.Generic.List[string]]::new()

                            if ($sync.OptProfiles) {
                                $dSpecs = Get-ProfileDebloatSpecs $hive.Root
                                $expectedCount += $dSpecs.Count
                                foreach ($s in $dSpecs) {
                                    if (Set-RegVal $s.Path $s.Name $s.Val $s.Type) { $okCount++ }
                                    if (Test-RegVal $s.Path $s.Name $s.Val) { $verifiedCount++ } else { $failedNames.Add($s.Name) }
                                }

                                if ($sync.IsWin11) {
                                    $expectedCount++
                                    if (Set-RegVal "$($hive.Root)\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" '' '' 'REG_SZ') { $okCount++ }
                                    if (Test-Win11ClassicMenu $hive.Root) { $verifiedCount++ } else { $failedNames.Add('Win11ClassicMenu') }
                                }

                                $runKey = "$($hive.Root)\Software\Microsoft\Windows\CurrentVersion\Run"
                                foreach ($valName in (Get-RegValueNames $runKey)) {
                                    if ($valName -match 'OneDrive|Teams|MicrosoftEdgeAutoLaunch') {
                                        if (Remove-RegVal $runKey $valName) {
                                            $runCleaned++
                                            if ($valName -match 'OneDrive') { $odProfRunCleaned++ }
                                        }
                                    }
                                }
                            }

                            if ($sync.OptVisuals) {
                                $vSpecs = Get-ProfileVisualSpecs $hive.Root
                                $expectedCount += $vSpecs.Count
                                foreach ($v in $vSpecs) {
                                    if (Set-RegVal $v.Path $v.Name $v.Val $v.Type) { $okCount++ }
                                    if (Test-RegVal $v.Path $v.Name $v.Val) { $verifiedCount++ } else { $failedNames.Add($v.Name) }
                                }
                            }

                            if ($expectedCount -gt 0) {
                                if ($verifiedCount -eq $expectedCount) {
                                    Write-Log ([string]::Format((Get-Tr 'LogProfOk'), $profile.Name, $okCount, $expectedCount, $verifiedCount, $runCleaned))
                                } else {
                                    $failStr = $failedNames -join ', '
                                    Write-Log ([string]::Format((Get-Tr 'LogProfWarn'), $profile.Name, $okCount, $expectedCount, $verifiedCount, $runCleaned, $failStr))
                                }
                            }

                            if ($sync.OptDefaultWallpaper -and $defaultImgs) {
                                $wSpecs = @(
                                    @{ Path = "$($hive.Root)\Control Panel\Desktop";                                           Name = 'WallPaper';                        Val = $defaultImgs.Desktop; Type = 'REG_SZ'    },
                                    @{ Path = "$($hive.Root)\Control Panel\Desktop";                                           Name = 'WallpaperStyle';                   Val = '10';                 Type = 'REG_SZ'    },
                                    @{ Path = "$($hive.Root)\Control Panel\Desktop";                                           Name = 'TileWallpaper';                    Val = '0';                  Type = 'REG_SZ'    },
                                    @{ Path = "$($hive.Root)\Software\Microsoft\Windows\CurrentVersion\Policies\System";    Name = 'Wallpaper';                        Val = $defaultImgs.Desktop; Type = 'REG_SZ'    },
                                    @{ Path = "$($hive.Root)\Software\Microsoft\Windows\CurrentVersion\Policies\System";    Name = 'WallpaperStyle';                   Val = '10';                 Type = 'REG_SZ'    },
                                    @{ Path = "$($hive.Root)\Software\Microsoft\Windows\CurrentVersion\Policies\ActiveDesktop"; Name = 'NoChangingWallPaper';          Val = '1';                  Type = 'REG_DWORD' },
                                    @{ Path = "$($hive.Root)\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name = 'RotatingLockScreenEnabled';     Val = '0';                  Type = 'REG_DWORD' },
                                    @{ Path = "$($hive.Root)\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"; Name = 'RotatingLockScreenOverlayEnabled'; Val = '0';               Type = 'REG_DWORD' }
                                )
                                $wVer = 0
                                foreach ($ws in $wSpecs) {
                                    $null = Set-RegVal $ws.Path $ws.Name $ws.Val $ws.Type
                                    if (Test-RegVal $ws.Path $ws.Name $ws.Val) { $wVer++ }
                                }
                                if ($isCurrentActive) {
                                    try {
                                        if ('AutoDebloaterNative' -as [type]) {
                                            [AutoDebloaterNative]::SetWallpaper($defaultImgs.Desktop)
                                        }
                                    } catch {}
                                }
                                if ($wVer -eq $wSpecs.Count) {
                                    Write-Log ([string]::Format((Get-Tr 'LogProfWallOk'), $profile.Name, $wVer, $wSpecs.Count))
                                } else {
                                    Write-Log ([string]::Format((Get-Tr 'LogProfWallWarn'), $profile.Name, $wVer, $wSpecs.Count))
                                }
                            }

                            if ($sync.OptRemoveOneDrive) {
                                $odRunKey = "$($hive.Root)\Software\Microsoft\Windows\CurrentVersion\Run"
                                foreach ($vn in (Get-RegValueNames $odRunKey)) {
                                    $vData = "$(Get-RegValueRaw $odRunKey $vn)"
                                    if ($vn -match 'OneDrive' -or $vData -match 'OneDrive') {
                                        if (Remove-RegVal $odRunKey $vn) { $odProfRunCleaned++ }
                                    }
                                }
                                $odUserClsid = "$($hive.Root)\Software\Classes\CLSID\{018D5C66-4533-4307-9B53-224DE2ED1FE6}"
                                if (Test-RegKeyExists $odUserClsid) {
                                    $null = Set-RegVal $odUserClsid 'System.IsPinnedToNameSpaceTree' '0' 'REG_DWORD'
                                }
                            }

                            if ($sync.OptKeyboard -and $kbdOrderedSpecs) {
                                $kRes = Set-ProfileKeyboardLayouts -RegRoot $hive.Root -OrderedSpecs $kbdOrderedSpecs -ReplaceOthers ([bool]$sync.OptKbdReplace) -IsActiveCurrentUser $isCurrentActive
                                if ($kRes.Ok) {
                                    Write-Log ([string]::Format((Get-Tr 'LogProfKbdOk'), $profile.Name, $kbdDefName, $kbdOrderedSpecs[0].Tip, $kbdSetLabel))
                                } else {
                                    Write-Log ([string]::Format((Get-Tr 'LogProfKbdWarn'), $profile.Name, $kRes.Failed))
                                }
                            }
                        } finally {
                            Dismount-ProfileHive $hive
                        }
                    }
                }

                $sync.ProfilesDone = $idx
                $sync.Progress = 25 + [int](45 * ($idx / [math]::Max(1, $profiles.Count)))
            }
            if ($sync.OptAppCaches) {
                Write-Log ([string]::Format((Get-Tr 'LogAppCacheDone'), $appCacheDirsCleaned))
            }
            if ($sync.OptRemoveOneDrive) {
                Write-Log ([string]::Format((Get-Tr 'LogODProfSummary'), $odProfBinsCleaned, $odProfRunCleaned))
            }
            $sync.Step2 = 'done'
        } else {
            $sync.Step2    = 'skip'
            Write-Log (Get-Tr 'LogProfUserSkip')
            $sync.Progress = 70
        }

        if (Test-Cancelled) { return }

        # --- ЭТАП 3: Системная очистка диска + WinSxS + Сеть/Печать + Целостность + Проводник ---
        $needExpRestart = ($sync.OptRestartExplorer -and ($sync.PostAction -eq 'none'))
        if ($sync.OptSysClean -or $sync.OptWinSxS -or $sync.OptNetPrint -or $sync.OptDomainSync -or $sync.OptSfcDism -or $needExpRestart) {
            $sync.Step3 = 'run'

            if ($sync.OptSysClean) {
                $sync.StatusKey  = 'StStep3'
                $sync.StatusArgs = @()

                Write-Log ([string]::Format((Get-Tr 'LogRecycle'), $sync.SysDrive))
                cmd /c "rd /s /q `"$($sync.SysDrive)\`$Recycle.Bin`"" >$null 2>&1
                $sync.Progress = 74

                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }

                Write-Log (Get-Tr 'LogWU')
                $wuStates = @{}
                try {
                    foreach ($svcName in @('UsoSvc', 'wuauserv', 'bits')) {
                        $st = Stop-ServiceReliable $svcName 15
                        $wuStates[$svcName] = $st
                        if ($st.Exists) {
                            Write-Log ([string]::Format((Get-Tr 'LogWUWait'), $svcName, $st.Status))
                        }
                    }

                    $wuDir = Join-Path $sync.SysRoot 'SoftwareDistribution\Download'
                    if (Test-Path -LiteralPath $wuDir) {
                        Clear-DirContentsFast $wuDir
                    }
                } finally {
                    foreach ($svcName in @('bits', 'wuauserv', 'UsoSvc')) {
                        if ($wuStates.ContainsKey($svcName) -and $wuStates[$svcName].Exists -and ($wuStates[$svcName].WasRunning -or $svcName -eq 'wuauserv')) {
                            try { Start-Service -Name $svcName -ErrorAction SilentlyContinue } catch {}
                        }
                    }
                }
                $sync.Progress = 79

                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }

                Write-Log (Get-Tr 'LogDO')
                if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) {
                    Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue | Out-Null
                }

                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                Write-Log (Get-Tr 'LogDumpsClean')
                foreach ($sysCleanDir in @(
                    (Join-Path $sync.SysRoot 'Temp'),
                    (Join-Path $sync.SysRoot 'Minidump'),
                    (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportArchive'),
                    (Join-Path $env:ProgramData 'Microsoft\Windows\WER\ReportQueue'),
                    (Join-Path $env:ProgramData 'Microsoft\Windows\WER\Temp')
                )) {
                    if ([System.IO.Directory]::Exists($sysCleanDir)) {
                        Clear-DirContentsFast $sysCleanDir
                    }
                }
                $memDmp = Join-Path $sync.SysRoot 'MEMORY.DMP'
                if ([System.IO.File]::Exists($memDmp)) {
                    try { [System.IO.File]::Delete($memDmp) } catch {}
                }
                foreach ($prDump in (Get-TargetUserProfiles).Profiles) {
                    $pDumps = Join-Path $prDump.FullName 'AppData\Local\CrashDumps'
                    if ([System.IO.Directory]::Exists($pDumps)) {
                        Clear-DirContentsFast $pDumps
                    }
                }
            }

            if ($sync.OptNetPrint) {
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                $sync.StatusKey  = 'StNetPrint'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogNetPrint')
                ipconfig /flushdns >$null 2>&1

                $spoolSt  = Stop-ServiceReliable 'Spooler' 10
                $spoolDir = Join-Path $sync.SysRoot 'System32\spool\PRINTERS'
                $removedJobs = 0
                try {
                    if (Test-Path -LiteralPath $spoolDir) {
                        $jobs = @(Get-ChildItem -LiteralPath $spoolDir -File -Force -ErrorAction SilentlyContinue)
                        foreach ($j in $jobs) {
                            try { Remove-Item -LiteralPath $j.FullName -Force -ErrorAction Stop; $removedJobs++ } catch {}
                        }
                    }
                } finally {
                    if ($spoolSt.Exists -and $spoolSt.WasRunning) {
                        try { Start-Service -Name 'Spooler' -ErrorAction SilentlyContinue } catch {}
                    }
                }
                Write-Log ([string]::Format((Get-Tr 'LogNetPrintDone'), $removedJobs))
                $sync.Progress = 83
            }

            if ($sync.OptDomainSync) {
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                $sync.StatusKey  = 'StDomainSync'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogDomainSync')
                try {
                    $tsvc = Get-Service -Name 'w32time' -ErrorAction SilentlyContinue
                    if ($tsvc -and $tsvc.Status -ne 'Running') {
                        Start-Service -Name 'w32time' -ErrorAction SilentlyContinue
                        Start-Sleep -Milliseconds 600
                    }
                } catch {}
                $w32Exe  = Join-Path $sync.SysRoot 'System32\w32tm.exe'
                $gpExe   = Join-Path $sync.SysRoot 'System32\gpupdate.exe'
                $w32Code = Invoke-SilentProcWait -ExePath $w32Exe -Arguments '/resync /force' -TimeoutSec 15
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                $gpCode  = Invoke-SilentProcWait -ExePath $gpExe -Arguments '/force' -TimeoutSec 45
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                if ($w32Code -eq 0 -and $gpCode -eq 0) {
                    Write-Log ([string]::Format((Get-Tr 'LogDomainSyncOk'), $w32Code, $gpCode))
                } else {
                    Write-Log ([string]::Format((Get-Tr 'LogDomainSyncWrn'), $w32Code, $gpCode))
                }
                $sync.Progress = 85
            }

            # Сначала восстановление целостности (RestoreHealth + SFC), и только потом очистка WinSxS
            if ($sync.OptSfcDism) {
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                $sync.StatusKey  = 'StSfcDism'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogSfcStart')
                $hCode = Invoke-ExternalLogged 'dism.exe' '/Online /Cleanup-Image /RestoreHealth'
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                if ($hCode -eq 0 -or $hCode -eq 3010) {
                    Write-Log ([string]::Format((Get-Tr 'LogDismHealthOk'), $hCode))
                } else {
                    Write-Log ([string]::Format((Get-Tr 'LogDismHealthErr'), $hCode))
                }
                $sync.Progress = 89
                $sCode = Invoke-ExternalLogged 'sfc.exe' '/scannow'
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                if ($sCode -eq 0 -or $sCode -eq 3010) {
                    Write-Log ([string]::Format((Get-Tr 'LogSfcOk'), $sCode))
                } else {
                    Write-Log ([string]::Format((Get-Tr 'LogSfcErr'), $sCode))
                }
                $sync.Progress = 93
            }

            if ($sync.OptWinSxS) {
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                $sync.StatusKey  = 'StWinSxS'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogWinSxS')
                $dismCode = Invoke-ExternalLogged 'dism.exe' '/Online /Cleanup-Image /StartComponentCleanup'
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                if ($dismCode -eq 0 -or $dismCode -eq 3010) {
                    Write-Log ([string]::Format((Get-Tr 'LogWinSxSDone'), $dismCode))
                } else {
                    Write-Log ([string]::Format((Get-Tr 'LogWinSxSErr'), $dismCode))
                }
                $sync.Progress = 97
            }

            if ($needExpRestart) {
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                $sync.StatusKey  = 'StRestartExp'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogRestartExp')
                Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
                $expBack = $false
                for ($ew = 0; $ew -lt 20; $ew++) {
                    Start-Sleep -Milliseconds 500
                    if (Get-Process -Name explorer -ErrorAction SilentlyContinue) { $expBack = $true; break }
                }
                if (-not $expBack) {
                    try { Start-Process 'explorer.exe' } catch {}
                }
                Write-Log (Get-Tr 'LogRestartExpOk')
            }

            $sync.Step3 = 'done'
        } else {
            $sync.Step3 = 'skip'
            Write-Log (Get-Tr 'LogSysSkip')
        }

        if (Test-Cancelled) { return }

        # Подсчёт освобождённого места на системном диске и времени выполнения
        $freeAfter  = (Get-PSDrive -Name $sync.SysDriveLetter -ErrorAction SilentlyContinue).Free
        $freedBytes = $freeAfter - $freeBefore
        if ($freedBytes -lt 0) { $freedBytes = 0 }
        $freedMB = [math]::Round(($freedBytes / 1MB), 1)
        $sync.FreedMB = $freedMB

        if ($freedMB -ge 1024) {
            $freedFormatted = "$([math]::Round(($freedMB / 1024), 2)) $(Get-Tr 'UnitGB')"
        } else {
            $freedFormatted = "$freedMB $(Get-Tr 'UnitMB')"
        }

        $sw.Stop()
        $sync.ElapsedSec = [int]$sw.Elapsed.TotalSeconds
        $durStr = Format-DurationText $sync.ElapsedSec

        $sync.Progress = 100
        Write-Log ([string]::Format((Get-Tr 'LogDoneTimed'), $sync.SysDrive, $freedFormatted, $durStr))

        # Сбор итоговой карточки ПК для Inventory.csv (быстро, <150 мс)
        try {
            $hwEnd    = Get-HardwareSummaryFast
            $polEnd   = 0
            foreach ($p in $hklmPolicies) { if (Test-RegVal $p.Path $p.Name $p.Val) { $polEnd++ } }
            $odPolEnd = 0
            if (Test-RegVal 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSyncNGSC' '1') { $odPolEnd++ }
            if (Test-RegVal 'HKLM\SOFTWARE\Policies\Microsoft\Windows\OneDrive' 'DisableFileSync' '1')     { $odPolEnd++ }
            $odTaskEnd = Get-OneDriveTasksCountFast
            $profEnd   = (Get-TargetUserProfiles).Profiles
            $odProfEnd = 0
            foreach ($prE in $profEnd) {
                if ([System.IO.File]::Exists((Join-Path $prE.FullName 'AppData\Local\Microsoft\OneDrive\OneDrive.exe'))) { $odProfEnd++ }
            }
            $npEnd = 0
            foreach ($np in $browserNoPassPolicies) { if (Test-RegVal $np.Path $np.Name $np.Val) { $npEnd++ } }
            $staleEnd   = @(Get-StaleProfileCandidates $sync.StaleDays).Count
            $freeAfterG = if ($freeAfter -gt 0) { [math]::Round(($freeAfter / 1GB), 1) } else { $sync.FreeGBStart }
            $nowDt      = Get-Date
            $sync.InvRecord = @{
                Date              = $nowDt.ToString('yyyy-MM-dd')
                Time              = $nowDt.ToString('HH:mm:ss')
                Mode              = 'Run'
                PCName            = $sync.PCName
                OS                = $sync.OSShortName
                Build             = $sync.OSBuild
                CPU               = $hwEnd.CPU
                RAM_GB            = $hwEnd.RAM_GB
                DiskModel         = $hwEnd.DiskModel
                DiskHealth        = $hwEnd.DiskHealth
                FreeBefore_GB     = $sync.FreeGBStart
                FreeAfter_GB      = $freeAfterG
                Freed_GB          = [math]::Round(($freedMB / 1024.0), 2)
                Policies          = "$polEnd/$($hklmPolicies.Count)"
                OneDrivePolicy    = "$odPolEnd/2"
                OneDriveTasks     = $odTaskEnd
                OneDriveProfiles  = $odProfEnd
                BrowserNoPass     = "$npEnd/4"
                StaleProfiles180d = $staleEnd
                ProfilesTotal     = $profEnd.Count
                Duration_Sec      = $sync.ElapsedSec
                Warnings          = $sync.RunWarnCount
                Errors            = $sync.RunErrCount
            }
        } catch {}
    }
    catch {
        if (-not $sync.CancelRequested) {
            $lineInfo = if ($_.InvocationInfo -and $_.InvocationInfo.ScriptLineNumber) { " (line $($_.InvocationInfo.ScriptLineNumber))" } else { '' }
            Write-Log "[ERROR]$lineInfo $($_.Exception.Message)"
            $sync.HasError = $true
            if ($sync.IsAuditMode) {
                $sync.StatusKey  = 'StAuditErr'
                $sync.StatusArgs = @()
            }
        } else {
            $null = Test-Cancelled
        }
    }
    finally {
        Clear-LeftoverAduiHives
        $sw.Stop()
        $sync.ElapsedSec = [int]$sw.Elapsed.TotalSeconds
        $sync.IsRunning  = $false
        if ($sync.IsAuditMode) {
            $sync.AuditFinished = $true
        } else {
            $sync.IsFinished = $true
        }
    }
}


# ================= МОДУЛЬ АВТООБНОВЛЕНИЯ (GITHUB RELEASES) =================
$updateCheckScript = {
    param($Owner, $Repo, $CurrentVer)

    function ConvertTo-SafeVer([string]$v) {
        if (-not $v) { return $null }
        $c = $v.Trim().TrimStart('v', 'V')
        if ($c -match '^(\d+(?:\.\d+){0,3})') {
            $n = $matches[1]
            if ($n -notmatch '\.') { $n = "$n.0" }
            try { return [System.Version]::Parse($n) } catch { return $null }
        }
        return $null
    }

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $req = [System.Net.HttpWebRequest]::Create("https://github.com/$Owner/$Repo/releases/latest")
        $req.Method            = 'GET'
        $req.AllowAutoRedirect = $false
        $req.Timeout           = 4000
        $req.ReadWriteTimeout  = 4000
        $req.UserAgent         = "AutoDebloaterUI/$CurrentVer"

        $targetUrl = ''
        try {
            $resp = $req.GetResponse()
            $loc  = $resp.Headers['Location']
            $uri  = if ($resp.ResponseUri) { $resp.ResponseUri.AbsoluteUri } else { '' }
            $resp.Close()
            $targetUrl = if ($loc) { $loc } else { $uri }
        } catch [System.Net.WebException] {
            if ($_.Exception.Response) {
                $loc = $_.Exception.Response.Headers['Location']
                if ($loc) { $targetUrl = $loc }
                $_.Exception.Response.Close()
            }
        }

        if ($targetUrl -match '/releases/tag/([^/?#]+)') {
            $tag       = $matches[1].Trim()
            $remoteVer = ConvertTo-SafeVer $tag
            $localVer  = ConvertTo-SafeVer $CurrentVer
            if ($remoteVer -and $localVer -and ($remoteVer -gt $localVer)) {
                return @{
                    Available  = $true
                    Checked    = $true
                    Tag        = $tag
                    VersionStr = $remoteVer.ToString()
                    ReleaseUrl = "https://github.com/$Owner/$Repo/releases/tag/$tag"
                }
            }
            return @{ Available = $false; Checked = $true; Tag = $tag }
        }
    } catch {}
    return @{ Available = $false; Checked = $false }
}

$updateDownloadScript = {
    param($Owner, $Repo, $Tag, $ExpectedVerStr, $CurrentVer, $TargetBatPath, [bool]$UpdateConfig = $false)

    function ConvertTo-SafeVer([string]$v) {
        if (-not $v) { return $null }
        $c = $v.Trim().TrimStart('v', 'V')
        if ($c -match '^(\d+(?:\.\d+){0,3})') {
            $n = $matches[1]
            if ($n -notmatch '\.') { $n = "$n.0" }
            try { return [System.Version]::Parse($n) } catch { return $null }
        }
        return $null
    }

    try {
        if (-not $TargetBatPath) { throw 'Original script path is unknown.' }
        $parentDir = Split-Path -Parent $TargetBatPath
        if (-not $parentDir -or -not (Test-Path -LiteralPath $parentDir -PathType Container)) {
            throw "Folder not found: $parentDir"
        }

        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $expectedVer = ConvertTo-SafeVer $ExpectedVerStr
        $wc = New-Object System.Net.WebClient
        $wc.Headers.Add('User-Agent', "AutoDebloaterUI/$CurrentVer")

        $rawText    = $null
        $rawCfgText = $null
        try {
            # 1. Прямое скачивание AutoDebloaterUI.bat из тега релиза
            try {
                $rawUrl = "https://raw.githubusercontent.com/$Owner/$Repo/$Tag/AutoDebloaterUI.bat"
                $bytes  = $wc.DownloadData($rawUrl)
                if ($bytes -and $bytes.Length -gt 20000) {
                    $txt = [System.Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF)
                    if ($txt.StartsWith('@echo off') -and $txt.Contains('###PS_START###')) {
                        $verOk = $true
                        if ($txt -match '\$appVersion\s*=\s*''([^'']+)''') {
                            $dlVer = ConvertTo-SafeVer $matches[1]
                            if ($dlVer -and $expectedVer -and ($dlVer -lt $expectedVer)) {
                                $verOk = $false
                            }
                        }
                        if ($verOk) { $rawText = $txt }
                    }
                }
            } catch {}

            # 1b. Опциональное скачивание config.json (если пользователь отметил галочку)
            if ($UpdateConfig) {
                try {
                    $cfgUrl   = "https://raw.githubusercontent.com/$Owner/$Repo/$Tag/config.json"
                    $cfgBytes = $wc.DownloadData($cfgUrl)
                    if ($cfgBytes -and $cfgBytes.Length -gt 20) {
                        $cTxt = [System.Text.Encoding]::UTF8.GetString($cfgBytes).TrimStart([char]0xFEFF)
                        $parsedCfg = $cTxt | ConvertFrom-Json -ErrorAction Stop
                        if ($parsedCfg) { $rawCfgText = $cTxt }
                    }
                } catch {}
            }

            # 2. Резервный вариант: извлечение из ZIP-архива релиза
            if ((-not $rawText) -or ($UpdateConfig -and (-not $rawCfgText))) {
                try {
                    Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
                    $zipUrl   = "https://github.com/$Owner/$Repo/releases/download/$Tag/AutoDebloaterUI-$Tag.zip"
                    $zipBytes = $wc.DownloadData($zipUrl)
                    if ($zipBytes -and $zipBytes.Length -gt 5000) {
                        $ms  = [System.IO.MemoryStream]::new($zipBytes)
                        $arc = [System.IO.Compression.ZipArchive]::new($ms, [System.IO.Compression.ZipArchiveMode]::Read)
                        try {
                            if (-not $rawText) {
                                $entry = $arc.Entries | Where-Object { $_.Name -ieq 'AutoDebloaterUI.bat' } | Select-Object -First 1
                                if ($entry) {
                                    $sr  = [System.IO.StreamReader]::new($entry.Open(), [System.Text.Encoding]::UTF8)
                                    $txt = $sr.ReadToEnd().TrimStart([char]0xFEFF)
                                    $sr.Close()
                                    if ($txt.StartsWith('@echo off') -and $txt.Contains('###PS_START###') -and $txt.Length -gt 20000) {
                                        $rawText = $txt
                                    }
                                }
                            }
                            if ($UpdateConfig -and (-not $rawCfgText)) {
                                $cEntry = $arc.Entries | Where-Object { $_.Name -ieq 'config.json' } | Select-Object -First 1
                                if ($cEntry) {
                                    $csr  = [System.IO.StreamReader]::new($cEntry.Open(), [System.Text.Encoding]::UTF8)
                                    $cTxt = $csr.ReadToEnd().TrimStart([char]0xFEFF)
                                    $csr.Close()
                                    $parsedCfg = $cTxt | ConvertFrom-Json -ErrorAction Stop
                                    if ($parsedCfg) { $rawCfgText = $cTxt }
                                }
                            }
                        } finally {
                            $arc.Dispose()
                            $ms.Dispose()
                        }
                    }
                } catch {}
            }
        } finally {
            $wc.Dispose()
        }

        if (-not $rawText) {
            throw 'Failed to download or validate AutoDebloaterUI.bat from GitHub.'
        }

        # Нормализация переносов строк в Windows CRLF и запись в UTF-8 без BOM
        $crlfText = $rawText -replace "`r`n", "`n" -replace "`n", "`r`n"
        [System.IO.File]::WriteAllText($TargetBatPath, $crlfText, [System.Text.UTF8Encoding]::new($false))

        if (-not (Test-Path -LiteralPath $TargetBatPath) -or ((Get-Item -LiteralPath $TargetBatPath).Length -lt 20000)) {
            throw 'Updated file verification failed.'
        }

        $cfgUpdated = $false
        if ($UpdateConfig -and $rawCfgText) {
            try {
                $targetCfgPath = Join-Path $parentDir 'config.json'
                [System.IO.File]::WriteAllText($targetCfgPath, $rawCfgText, [System.Text.UTF8Encoding]::new($false))
                $cfgUpdated = $true
            } catch {}
        }

        return @{ Success = $true; Path = $TargetBatPath; ConfigUpdated = $cfgUpdated; Error = '' }
    } catch {
        return @{ Success = $false; Path = $TargetBatPath; Error = $_.Exception.Message }
    }
}


$winUtilCacheScript = {
    param($SrcDir, $WorkDir, $CurrentVer)
    try {
        if (-not $SrcDir -or -not (Test-Path -LiteralPath $SrcDir -PathType Container)) {
            throw 'Source folder unavailable (USB removed or path invalid).'
        }
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wc = New-Object System.Net.WebClient
        $wc.Headers.Add('User-Agent', "AutoDebloaterUI/$CurrentVer")
        try {
            $bytes = $wc.DownloadData('https://christitus.com/win')
        } finally {
            $wc.Dispose()
        }
        if (-not $bytes -or $bytes.Length -lt 15000) {
            throw 'Downloaded WinUtil script is empty or incomplete.'
        }
        $txt = [System.Text.Encoding]::UTF8.GetString($bytes).TrimStart([char]0xFEFF)
        $targetSrc  = Join-Path $SrcDir  'winutil.ps1'
        $targetWork = Join-Path $WorkDir 'winutil.ps1'
        [System.IO.File]::WriteAllText($targetSrc,  $txt, [System.Text.UTF8Encoding]::new($true))
        try { [System.IO.File]::WriteAllText($targetWork, $txt, [System.Text.UTF8Encoding]::new($true)) } catch {}
        return @{ Success = $true; Path = $targetSrc; SizeKB = [math]::Round(($bytes.Length / 1KB), 1); Error = '' }
    } catch {
        return @{ Success = $false; Path = ''; SizeKB = 0; Error = $_.Exception.Message }
    }
}

# ================= ТИХИЙ РЕЖИМ (/silent) БЕЗ ОКНА WPF =================
if ($cliSilent) {
    # Инициализация потокового файла лога (пишется построчно в реальном времени, не теряется при сбое)
    $logFileName = "AutoDebloaterUI_v${appVersion}_${pcName}_$((Get-Date).ToString('yyyyMMdd_HHmmss')).txt"
    $liveLogFile = ''
    if ($srcPath -and (Test-Path -LiteralPath $srcPath)) {
        try {
            $logsDir = Join-Path $srcPath 'Logs'
            if (-not (Test-Path -LiteralPath $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }
            $candLog = Join-Path $logsDir $logFileName
            [System.IO.File]::WriteAllText($candLog, '', [System.Text.UTF8Encoding]::new($true))
            $liveLogFile = $candLog
        } catch {}
    }
    if (-not $liveLogFile) {
        try {
            $fbDir = "$sysDrive\AutoDebloaterUI_Logs"
            if (-not (Test-Path -LiteralPath $fbDir)) { New-Item -ItemType Directory -Path $fbDir -Force | Out-Null }
            $candLog = Join-Path $fbDir $logFileName
            [System.IO.File]::WriteAllText($candLog, '', [System.Text.UTF8Encoding]::new($true))
            $liveLogFile = $candLog
        } catch {}
    }
    $sync.LiveLogPath = $liveLogFile

    Set-StayAwake $true
    try {
        $sync.IsRunning   = $true
        $sync.IsAuditMode = $cliAudit
        & $workerScript $sync
    } finally {
        Set-StayAwake $false
    }

    if (-not $cliNoUpdate) {
        $updInfo = & $updateCheckScript $repoOwner $repoName $appVersion
        if ($updInfo -and $updInfo.Available) {
            $tsUpd   = (Get-Date).ToString('HH:mm:ss')
            $updLine = "[$tsUpd] $([string]::Format($L[$sync.Lang].LogUpdAvail, $updInfo.Tag, $appVersion))"
            $sync.LogAll.Enqueue($updLine)
            if ($liveLogFile) {
                try { [System.IO.File]::AppendAllText($liveLogFile, ($updLine + "`r`n"), [System.Text.UTF8Encoding]::new($false)) } catch {}
            }
        }
    }

    if ($sync.OptInventoryCsv -and $sync.InvRecord) {
        $invWritten = $null
        if ($srcPath -and (Test-Path -LiteralPath $srcPath)) {
            $invWritten = Write-InventoryCsvRow -TargetDir $srcPath -Rec $sync.InvRecord
        }
        if (-not $invWritten) {
            try {
                $fbBase = "$sysDrive\AutoDebloaterUI_Logs"
                if (-not (Test-Path -LiteralPath $fbBase)) { New-Item -ItemType Directory -Path $fbBase -Force | Out-Null }
                $null = Write-InventoryCsvRow -TargetDir $fbBase -Rec $sync.InvRecord
            } catch {}
        }
    }

    if ((-not $cliAudit) -and (-not $cliNoShutdown)) {
        if ($sync.PostAction -eq 'shutdown') {
            shutdown /s /t 20 /c "AutoDebloaterUI silent run finished. Shutting down in 20 seconds..."
        } elseif ($sync.PostAction -eq 'reboot') {
            shutdown /r /t 20 /c "AutoDebloaterUI silent run finished. Rebooting in 20 seconds..."
        }
    }

    # Реальные коды возврата для RMM / GPO / Планировщика: 0=OK, 1=WARN, 2=ERROR, 3=CANCELLED
    $exitCode = 0
    if ($sync.WasCancelled) { $exitCode = 3 }
    elseif ($sync.HasError -or ($sync.RunErrCount -gt 0)) { $exitCode = 2 }
    elseif ($sync.RunWarnCount -gt 0) { $exitCode = 1 }

    Invoke-SelfCleanup
    exit $exitCode
}

# ================= ГРАФИЧЕСКИЙ РЕЖИМ (WPF) =================
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AutoDebloaterUI"
        Width="920" Height="810" MinWidth="780" MinHeight="660"
        WindowStartupLocation="CenterScreen"
        Background="#111318" Foreground="#E5E7EB"
        FontFamily="Segoe UI" ResizeMode="CanResizeWithGrip">
    <Window.Resources>
        <Style TargetType="ToolTip">
            <Setter Property="Background" Value="#1E2430"/>
            <Setter Property="Foreground" Value="#E5E7EB"/>
            <Setter Property="BorderBrush" Value="#3B82F6"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="12,10"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="HasDropShadow" Value="True"/>
            <Setter Property="ContentTemplate">
                <Setter.Value>
                    <DataTemplate>
                        <TextBlock Text="{Binding}" TextWrapping="Wrap" MaxWidth="500" LineHeight="18"/>
                    </DataTemplate>
                </Setter.Value>
            </Setter>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ToolTip">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ContentPresenter Content="{TemplateBinding Content}"
                                              ContentTemplate="{TemplateBinding ContentTemplate}"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="CardBorder" TargetType="Border">
            <Setter Property="Background" Value="#1A1D24"/>
            <Setter Property="BorderBrush" Value="#2A2F3A"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="CornerRadius" Value="8"/>
            <Setter Property="Padding" Value="12,10"/>
        </Style>

        <Style x:Key="ModernButton" TargetType="Button">
            <Setter Property="Foreground" Value="#FFFFFF"/>
            <Setter Property="Background" Value="#2563EB"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="15,8"/>
            <Setter Property="FontSize" Value="13"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bg" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bg" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="bg" Property="Opacity" Value="0.75"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bg" Property="Opacity" Value="0.4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SecondaryButton" TargetType="Button" BasedOn="{StaticResource ModernButton}">
            <Setter Property="Background" Value="#272C36"/>
            <Setter Property="Foreground" Value="#E5E7EB"/>
            <Setter Property="BorderBrush" Value="#374151"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="12,8"/>
            <Setter Property="FontSize" Value="12.5"/>
        </Style>

        <Style x:Key="AuditButton" TargetType="Button" BasedOn="{StaticResource SecondaryButton}">
            <Setter Property="Background" Value="#1E293B"/>
            <Setter Property="BorderBrush" Value="#3B82F6"/>
            <Setter Property="Foreground" Value="#93C5FD"/>
        </Style>

        <Style x:Key="DangerButton" TargetType="Button" BasedOn="{StaticResource ModernButton}">
            <Setter Property="Background" Value="#DC2626"/>
            <Setter Property="Foreground" Value="#FFFFFF"/>
        </Style>

        <Style x:Key="PresetButton" TargetType="Button">
            <Setter Property="Foreground" Value="#CBD5E1"/>
            <Setter Property="Background" Value="#232834"/>
            <Setter Property="BorderBrush" Value="#374151"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="9,3"/>
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bg" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="4" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bg" Property="BorderBrush" Value="#3B82F6"/>
                                <Setter TargetName="bg" Property="Background" Value="#2A3140"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bg" Property="Opacity" Value="0.4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="LangButton" TargetType="Button">
            <Setter Property="Foreground" Value="#9CA3AF"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="9,4"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bg" Background="{TemplateBinding Background}"
                                CornerRadius="4" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bg" Property="Opacity" Value="0.88"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ModernCheckBox" TargetType="CheckBox">
            <Setter Property="Foreground" Value="#E5E7EB"/>
            <Setter Property="FontSize" Value="12.5"/>
            <Setter Property="Margin" Value="0,1"/>
            <Setter Property="Padding" Value="4,2"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="ToolTipService.InitialShowDelay" Value="250"/>
            <Setter Property="ToolTipService.ShowDuration" Value="40000"/>
            <Setter Property="ToolTipService.BetweenShowDelay" Value="100"/>
            <Setter Property="ToolTipService.ShowOnDisabled" Value="True"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <Border x:Name="rowBg" Background="Transparent" CornerRadius="5" Padding="{TemplateBinding Padding}">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <Border x:Name="box" Grid.Column="0" Width="17" Height="17" CornerRadius="4"
                                        Background="#111318" BorderBrush="#4B5563" BorderThickness="1.5"
                                        Margin="0,0,9,0" VerticalAlignment="Center">
                                    <Path x:Name="checkMark" Data="M 2.5,7.5 L 6,11 L 12.5,3.5"
                                          Stroke="#FFFFFF" StrokeThickness="2" StrokeStartLineCap="Round"
                                          StrokeEndLineCap="Round" Visibility="Collapsed"/>
                                </Border>
                                <ContentPresenter Grid.Column="1" VerticalAlignment="Center"/>
                                <Border x:Name="infoBadge" Grid.Column="2" Width="16" Height="16" CornerRadius="8"
                                        Background="#232834" BorderBrush="#374151" BorderThickness="1"
                                        Margin="8,0,2,0" VerticalAlignment="Center">
                                    <TextBlock Text="?" FontSize="10" FontWeight="Bold" Foreground="#9CA3AF"
                                               HorizontalAlignment="Center" VerticalAlignment="Center"/>
                                </Border>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="box" Property="Background" Value="#2563EB"/>
                                <Setter TargetName="box" Property="BorderBrush" Value="#3B82F6"/>
                                <Setter TargetName="checkMark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="rowBg" Property="Background" Value="#222631"/>
                                <Setter TargetName="box" Property="BorderBrush" Value="#60A5FA"/>
                                <Setter TargetName="infoBadge" Property="BorderBrush" Value="#3B82F6"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.55"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="SegButton" TargetType="Button">
            <Setter Property="Foreground" Value="#9CA3AF"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Padding" Value="9,3"/>
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="bg" Background="{TemplateBinding Background}"
                                CornerRadius="4" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="bg" Property="Opacity" Value="0.88"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="bg" Property="Opacity" Value="0.4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ToolChipButton" TargetType="Button" BasedOn="{StaticResource PresetButton}">
            <Setter Property="Padding" Value="8,2.5"/>
            <Setter Property="FontSize" Value="10.5"/>
            <Setter Property="Background" Value="#1B2230"/>
            <Setter Property="BorderBrush" Value="#2D3748"/>
            <Setter Property="Foreground" Value="#CBD5E1"/>
        </Style>

        <Style x:Key="CompactCheckBox" TargetType="CheckBox">
            <Setter Property="Foreground" Value="#CBD5E1"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="ToolTipService.InitialShowDelay" Value="250"/>
            <Setter Property="ToolTipService.ShowDuration" Value="20000"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Border x:Name="box" Width="15" Height="15" CornerRadius="3.5"
                                    Background="#111318" BorderBrush="#4B5563" BorderThickness="1.5"
                                    Margin="0,0,7,0" VerticalAlignment="Center">
                                <Path x:Name="checkMark" Data="M 2,6.5 L 5,9.5 L 10.5,3"
                                      Stroke="#FFFFFF" StrokeThickness="1.8" StrokeStartLineCap="Round"
                                      StrokeEndLineCap="Round" Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="box" Property="Background" Value="#2563EB"/>
                                <Setter TargetName="box" Property="BorderBrush" Value="#3B82F6"/>
                                <Setter TargetName="checkMark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="box" Property="BorderBrush" Value="#60A5FA"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.5"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ModernProgressBar" TargetType="ProgressBar">
            <Setter Property="Height" Value="7"/>
            <Setter Property="Background" Value="#1F2430"/>
            <Setter Property="Foreground" Value="#3B82F6"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ProgressBar">
                        <Grid>
                            <Border x:Name="PART_Track" Background="{TemplateBinding Background}" CornerRadius="3.5"/>
                            <Border x:Name="PART_Indicator" Background="{TemplateBinding Foreground}"
                                    CornerRadius="3.5" HorizontalAlignment="Left"/>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Grid Margin="16,12,16,10">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- Шапка + плашка источника + переключатель языка -->
        <Grid Grid.Row="0" Margin="0,0,0,6">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>

            <StackPanel Grid.Column="0">
                <TextBlock Text="AutoDebloaterUI" FontSize="19" FontWeight="Bold" Foreground="#F9FAFB"/>
                <TextBlock x:Name="TxtConfigStatus" Text="..." FontSize="11.5" Foreground="#9CA3AF" Margin="0,1,0,0"/>
            </StackPanel>

            <Border x:Name="BadgeSource" Grid.Column="1" Background="#122B1E" BorderBrush="#1F5135" BorderThickness="1"
                    CornerRadius="6" Padding="10,5" VerticalAlignment="Center" Margin="10,0,10,0">
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <Ellipse x:Name="BadgeDot" Width="8" Height="8" Fill="#22C55E" Margin="0,0,8,0" VerticalAlignment="Center"/>
                    <TextBlock x:Name="TxtSourceBadge" Text="..." FontSize="11.5" Foreground="#86EFAC" FontWeight="SemiBold"/>
                </StackPanel>
            </Border>

            <Border Grid.Column="2" Background="#1A1D24" BorderBrush="#2A2F3A" BorderThickness="1"
                    CornerRadius="6" Padding="3" VerticalAlignment="Center">
                <StackPanel Orientation="Horizontal">
                    <Button x:Name="BtnLangRU" Style="{StaticResource LangButton}" Content="RU"/>
                    <Button x:Name="BtnLangEN" Style="{StaticResource LangButton}" Content="EN" Margin="2,0,0,0"/>
                </StackPanel>
            </Border>
        </Grid>

        <!-- Информационная строка о ПК + панель быстрых инструментов -->
        <Border Grid.Row="1" Background="#141821" BorderBrush="#242B38" BorderThickness="1" CornerRadius="6" Padding="10,4" Margin="0,0,0,8">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="TxtSysInfo" Grid.Column="0" Text="..." FontSize="11.5" FontFamily="Consolas"
                           Foreground="#93C5FD" VerticalAlignment="Center" TextTrimming="CharacterEllipsis" Margin="0,0,10,0"/>
                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                    <Button x:Name="BtnCacheWinUtil" Style="{StaticResource ToolChipButton}" Content="WinUtil Cache" Margin="0,0,5,0"/>
                    <Button x:Name="BtnRestartExp"   Style="{StaticResource ToolChipButton}" Content="Explorer ↻" Margin="0,0,5,0"/>
                    <Button x:Name="BtnSysRestore"   Style="{StaticResource ToolChipButton}" Content="System Restore" Margin="0,0,5,0"/>
                    <Button x:Name="BtnOpenFolder"   Style="{StaticResource ToolChipButton}" Content="Folder / Logs"/>
                </StackPanel>
            </Grid>
        </Border>

        <!-- 4 индикатора этапов -->
        <UniformGrid Grid.Row="2" Columns="4" Margin="0,0,0,8">
            <Border x:Name="Step1Box" Background="#1A1D24" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="6" Padding="10,6" Margin="0,0,5,0">
                <StackPanel>
                    <TextBlock x:Name="Step1Title" Text="..." FontSize="12" FontWeight="SemiBold" Foreground="#F3F4F6"/>
                    <TextBlock x:Name="Step1State" Text="..." FontSize="11" Foreground="#9CA3AF" Margin="0,1,0,0"/>
                </StackPanel>
            </Border>
            <Border x:Name="Step2Box" Background="#1A1D24" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="6" Padding="10,6" Margin="3,0,3,0">
                <StackPanel>
                    <TextBlock x:Name="Step2Title" Text="..." FontSize="12" FontWeight="SemiBold" Foreground="#F3F4F6"/>
                    <TextBlock x:Name="Step2State" Text="..." FontSize="11" Foreground="#9CA3AF" Margin="0,1,0,0"/>
                </StackPanel>
            </Border>
            <Border x:Name="Step3Box" Background="#1A1D24" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="6" Padding="10,6" Margin="3,0,3,0">
                <StackPanel>
                    <TextBlock x:Name="Step3Title" Text="..." FontSize="12" FontWeight="SemiBold" Foreground="#F3F4F6"/>
                    <TextBlock x:Name="Step3State" Text="..." FontSize="11" Foreground="#9CA3AF" Margin="0,1,0,0"/>
                </StackPanel>
            </Border>
            <Border x:Name="Step4Box" Background="#1A1D24" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="6" Padding="10,6" Margin="5,0,0,0">
                <StackPanel>
                    <TextBlock x:Name="Step4Title" Text="..." FontSize="12" FontWeight="SemiBold" Foreground="#F3F4F6"/>
                    <TextBlock x:Name="Step4State" Text="..." FontSize="11" Foreground="#9CA3AF" Margin="0,1,0,0"/>
                </StackPanel>
            </Border>
        </UniformGrid>

        <!-- Блок опций + быстрые пресеты + сохранить выбор -->
        <Border Grid.Row="3" Style="{StaticResource CardBorder}" Margin="0,0,0,8">
            <StackPanel>
                <Grid Margin="4,0,2,6">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="TxtOptionsHeader" Grid.Column="0" Text="..." FontSize="12" FontWeight="SemiBold" Foreground="#9CA3AF" VerticalAlignment="Center"/>
                    <StackPanel Grid.Column="2" Orientation="Horizontal">
                        <Button x:Name="BtnPresetSafe"  Style="{StaticResource PresetButton}" Content="Recommended" Margin="0,0,5,0"/>
                        <Button x:Name="BtnPresetFull"  Style="{StaticResource PresetButton}" Content="Full (IT)" Margin="0,0,5,0"/>
                        <Button x:Name="BtnPresetClean" Style="{StaticResource PresetButton}" Content="Cleanup Only" Margin="0,0,8,0"/>
                        <Button x:Name="BtnSavePreset"  Style="{StaticResource PresetButton}" Content="Save Selection" BorderBrush="#2563EB"/>
                    </StackPanel>
                </Grid>
                <ScrollViewer MaxHeight="260" VerticalScrollBarVisibility="Auto" Padding="0,0,4,0">
                    <StackPanel>
                        <CheckBox x:Name="ChkRestore"     Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkWinUtil"     Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkPolicies"    Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkProvisioned" Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkNoOneDrive"    Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkBrowserNoPass" Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkClassPower"    Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkHiber"         Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkProfiles"      Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkVisuals"       Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkStaleProfiles" Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkDefaultWall" Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkKeyboard"    Style="{StaticResource ModernCheckBox}"/>
                        <!-- Выпадающие меню выбора языков клавиатуры и раскладки по умолчанию -->
                        <Border x:Name="KbdConfigPanel" Margin="26,2,6,4" Padding="8,6"
                                Background="#141821" BorderBrush="#262D3B" BorderThickness="1" CornerRadius="6"
                                Visibility="Collapsed">
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="Auto"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>

                                <Button x:Name="BtnKbdMulti" Grid.Column="0" Style="{StaticResource ToolChipButton}"
                                        Content="Languages ▾" Padding="10,4" FontSize="11.5" Margin="0,0,8,0"
                                        BorderBrush="#3B82F6" Background="#172033" Foreground="#E5E7EB"/>

                                <Button x:Name="BtnKbdDefault" Grid.Column="1" Style="{StaticResource ToolChipButton}"
                                        Content="Default ▾" Padding="10,4" FontSize="11.5" Margin="0,0,10,0"
                                        BorderBrush="#22C55E" Background="#122B1E" Foreground="#86EFAC"/>

                                <CheckBox x:Name="ChkKbdReplace" Grid.Column="3" Style="{StaticResource CompactCheckBox}"
                                          VerticalAlignment="Center"/>

                                <!-- Popup 1: Мультивыбор языков клавиатуры -->
                                <Popup x:Name="KbdMultiPopup" PlacementTarget="{Binding ElementName=BtnKbdMulti}"
                                       Placement="Bottom" VerticalOffset="4" StaysOpen="False" AllowsTransparency="True">
                                    <Border Background="#181C24" BorderBrush="#3B82F6" BorderThickness="1" CornerRadius="7" Padding="10,8" Width="275">
                                        <StackPanel>
                                            <TextBlock x:Name="TxtKbdMultiTitle" Text="Select languages:" FontSize="11" FontWeight="SemiBold"
                                                       Foreground="#93C5FD" Margin="2,0,2,6"/>
                                            <ScrollViewer MaxHeight="230" VerticalScrollBarVisibility="Auto" Padding="0,0,4,0">
                                                <StackPanel x:Name="KbdMultiListPanel"/>
                                            </ScrollViewer>
                                            <Border BorderBrush="#262D3B" BorderThickness="0,1,0,0" Margin="0,7,0,0" Padding="0,6,0,0">
                                                <Button x:Name="BtnKbdMultiDone" Style="{StaticResource PresetButton}"
                                                        Content="Done" HorizontalAlignment="Right" Padding="14,3"
                                                        Background="#2563EB" BorderBrush="#3B82F6" Foreground="#FFFFFF"/>
                                            </Border>
                                        </StackPanel>
                                    </Border>
                                </Popup>

                                <!-- Popup 2: Выбор языка клавиатуры по умолчанию из выбранных -->
                                <Popup x:Name="KbdDefPopup" PlacementTarget="{Binding ElementName=BtnKbdDefault}"
                                       Placement="Bottom" VerticalOffset="4" StaysOpen="False" AllowsTransparency="True">
                                    <Border Background="#181C24" BorderBrush="#22C55E" BorderThickness="1" CornerRadius="7" Padding="10,8" MinWidth="240">
                                        <StackPanel>
                                            <TextBlock x:Name="TxtKbdDefTitle" Text="Default layout:" FontSize="11" FontWeight="SemiBold"
                                                       Foreground="#86EFAC" Margin="2,0,2,6"/>
                                            <StackPanel x:Name="KbdDefListPanel"/>
                                        </StackPanel>
                                    </Border>
                                </Popup>
                            </Grid>
                        </Border>
                        <CheckBox x:Name="ChkBrowsers"    Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkAppCaches"   Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkHistory"     Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkSysClean"    Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkWinSxS"      Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkNetPrint"    Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkDomainSync"  Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkSfcDism"     Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkRestartExp"  Style="{StaticResource ModernCheckBox}"/>
                    </StackPanel>
                </ScrollViewer>
                <!-- Нижняя панель опций: действие после завершения + автосохранение лога -->
                <Border BorderBrush="#262B36" BorderThickness="0,1,0,0" Margin="2,7,2,0" Padding="2,7,2,0">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel x:Name="PostActPanel" Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                            <TextBlock x:Name="TxtPostActLabel" Text="..." FontSize="11.5" FontWeight="SemiBold" Foreground="#9CA3AF"
                                       VerticalAlignment="Center" Margin="0,0,8,0"/>
                            <Border Background="#111318" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="5" Padding="2">
                                <StackPanel Orientation="Horizontal">
                                    <Button x:Name="BtnActNone"     Style="{StaticResource SegButton}" Content="None"/>
                                    <Button x:Name="BtnActReboot"   Style="{StaticResource SegButton}" Content="Reboot" Margin="2,0,0,0"/>
                                    <Button x:Name="BtnActShutdown" Style="{StaticResource SegButton}" Content="Shutdown" Margin="2,0,0,0"/>
                                </StackPanel>
                            </Border>
                        </StackPanel>
                        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                            <CheckBox x:Name="ChkInventoryCsv" Style="{StaticResource CompactCheckBox}" VerticalAlignment="Center" Margin="0,0,14,0"/>
                            <CheckBox x:Name="ChkAutoSaveLog"  Style="{StaticResource CompactCheckBox}" VerticalAlignment="Center"/>
                        </StackPanel>
                    </Grid>
                </Border>
            </StackPanel>
        </Border>

        <!-- Итоговая плашка статистики -->
        <Border Grid.Row="4" Style="{StaticResource CardBorder}" Margin="0,0,0,7" Padding="12,7">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="TxtStatus" Grid.Column="0" Text="..."
                           FontSize="12.5" Foreground="#D1D5DB" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                <Border Grid.Column="1" Background="#111318" CornerRadius="5" Padding="9,3" Margin="10,0,6,0">
                    <TextBlock x:Name="TxtTimerStat" Text="..." FontSize="11.5" FontFamily="Consolas" FontWeight="SemiBold" Foreground="#FCD34D"/>
                </Border>
                <Border Grid.Column="2" Background="#111318" CornerRadius="5" Padding="9,3" Margin="0,0,6,0">
                    <TextBlock x:Name="TxtProfilesStat" Text="..." FontSize="11.5" FontWeight="SemiBold" Foreground="#93C5FD"/>
                </Border>
                <Border Grid.Column="3" Background="#111318" CornerRadius="5" Padding="9,3">
                    <TextBlock x:Name="TxtFreedStat" Text="..." FontSize="11.5" FontWeight="SemiBold" Foreground="#86EFAC"/>
                </Border>
            </Grid>
        </Border>

        <!-- Прогресс-бар -->
        <ProgressBar x:Name="PrgMain" Grid.Row="5" Style="{StaticResource ModernProgressBar}" Minimum="0" Maximum="100" Value="0" Margin="0,0,0,7"/>

        <!-- Живой цветной лог с фильтром вывода и счётчиками WARN / ERR -->
        <Border Grid.Row="6" Background="#0B0D12" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="8" Padding="8,6,8,8">
            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>
                <Grid Grid.Row="0" Margin="2,0,2,5">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <StackPanel Grid.Column="0" Orientation="Horizontal" VerticalAlignment="Center">
                        <TextBlock x:Name="TxtLogFilterLabel" Text="Log:" FontSize="11" FontWeight="SemiBold" Foreground="#6B7280" VerticalAlignment="Center" Margin="0,0,6,0"/>
                        <Border Background="#141821" BorderBrush="#242B38" BorderThickness="1" CornerRadius="5" Padding="2">
                            <StackPanel Orientation="Horizontal">
                                <Button x:Name="BtnLogAll"     Style="{StaticResource SegButton}" Content="Detailed" Padding="8,2"/>
                                <Button x:Name="BtnLogCompact" Style="{StaticResource SegButton}" Content="Compact" Padding="8,2" Margin="2,0,0,0"/>
                                <Button x:Name="BtnLogSummary" Style="{StaticResource SegButton}" Content="Summary" Padding="8,2" Margin="2,0,0,0"/>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                    <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                        <Border x:Name="WarnCountBadge" Background="#141821" BorderBrush="#242B38" BorderThickness="1"
                                CornerRadius="4" Padding="7,2" Margin="0,0,5,0">
                            <TextBlock x:Name="TxtWarnCount" Text="WARN: 0" FontFamily="Consolas" FontSize="10.5"
                                       FontWeight="SemiBold" Foreground="#6B7280"/>
                        </Border>
                        <Border x:Name="ErrCountBadge" Background="#141821" BorderBrush="#242B38" BorderThickness="1"
                                CornerRadius="4" Padding="7,2">
                            <TextBlock x:Name="TxtErrCount" Text="ERR: 0" FontFamily="Consolas" FontSize="10.5"
                                       FontWeight="SemiBold" Foreground="#6B7280"/>
                        </Border>
                    </StackPanel>
                </Grid>
                <RichTextBox x:Name="TxtLog" Grid.Row="1" Background="Transparent" BorderThickness="0"
                             Foreground="#CBD5E1" FontFamily="Consolas" FontSize="11.5"
                             IsReadOnly="True" IsDocumentEnabled="False"
                             VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
                    <RichTextBox.Document>
                        <FlowDocument PagePadding="0"/>
                    </RichTextBox.Document>
                </RichTextBox>
            </Grid>
        </Border>

        <!-- Кнопки управления -->
        <Grid Grid.Row="7" Margin="0,9,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>

            <StackPanel Grid.Column="0" Orientation="Horizontal">
                <Button x:Name="BtnStart" Style="{StaticResource ModernButton}" Content="Start" Margin="0,0,8,0"/>
                <Button x:Name="BtnStop"  Style="{StaticResource DangerButton}" Content="Stop" Margin="0,0,8,0" Visibility="Collapsed"/>
                <Button x:Name="BtnAudit" Style="{StaticResource AuditButton}"  Content="PC Audit"/>
            </StackPanel>

            <StackPanel Grid.Column="2" Orientation="Horizontal">
                <Button x:Name="BtnCopyLog" Style="{StaticResource SecondaryButton}" Content="Copy Log" Margin="0,0,6,0"/>
                <Button x:Name="BtnSaveLog" Style="{StaticResource SecondaryButton}" Content="Save Log" Margin="0,0,6,0"/>
                <Button x:Name="BtnCancelShutdown" Style="{StaticResource DangerButton}" Content="Cancel Shutdown" Visibility="Collapsed"/>
                <Button x:Name="BtnClose" Style="{StaticResource SecondaryButton}" Content="Close"/>
            </StackPanel>
        </Grid>

        <!-- Нижняя строка: подсказка + бейдж обновления + версия в уголке -->
        <Grid Grid.Row="8" Margin="2,6,2,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBlock x:Name="TxtOptionsHint" Grid.Column="0" Text="..." FontSize="11" Foreground="#6B7280" VerticalAlignment="Center"/>
            <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center">
                <Button x:Name="BtnUpdateBadge" Style="{StaticResource PresetButton}" Content="Update"
                        Background="#122B1E" BorderBrush="#22C55E" Foreground="#86EFAC"
                        Padding="8,1.5" FontSize="10.5" Margin="0,0,8,0" Visibility="Collapsed"/>
                <Button x:Name="BtnVersion" Style="{StaticResource LangButton}" Content="v1.4.1" Padding="5,1" FontSize="11" Foreground="#6B7280" VerticalAlignment="Center"/>
            </StackPanel>
        </Grid>
    </Grid>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [System.Windows.Markup.XamlReader]::Load($reader)

$txtConfigStatus  = $window.FindName('TxtConfigStatus')
$txtSysInfo       = $window.FindName('TxtSysInfo')
$btnCacheWinUtil  = $window.FindName('BtnCacheWinUtil')
$btnRestartExp    = $window.FindName('BtnRestartExp')
$btnSysRestore    = $window.FindName('BtnSysRestore')
$btnOpenFolder    = $window.FindName('BtnOpenFolder')
$badgeSource      = $window.FindName('BadgeSource')
$badgeDot         = $window.FindName('BadgeDot')
$txtSourceBadge   = $window.FindName('TxtSourceBadge')
$btnLangRU        = $window.FindName('BtnLangRU')
$btnLangEN        = $window.FindName('BtnLangEN')
$step1Box         = $window.FindName('Step1Box')
$step1Title       = $window.FindName('Step1Title')
$step1State       = $window.FindName('Step1State')
$step2Box         = $window.FindName('Step2Box')
$step2Title       = $window.FindName('Step2Title')
$step2State       = $window.FindName('Step2State')
$step3Box         = $window.FindName('Step3Box')
$step3Title       = $window.FindName('Step3Title')
$step3State       = $window.FindName('Step3State')
$step4Box         = $window.FindName('Step4Box')
$step4Title       = $window.FindName('Step4Title')
$step4State       = $window.FindName('Step4State')
$txtOptionsHeader = $window.FindName('TxtOptionsHeader')
$txtOptionsHint   = $window.FindName('TxtOptionsHint')
$btnVersion       = $window.FindName('BtnVersion')
$btnUpdateBadge   = $window.FindName('BtnUpdateBadge')
$btnPresetSafe    = $window.FindName('BtnPresetSafe')
$btnPresetFull    = $window.FindName('BtnPresetFull')
$btnPresetClean   = $window.FindName('BtnPresetClean')
$btnSavePreset    = $window.FindName('BtnSavePreset')
$chkRestore       = $window.FindName('ChkRestore')
$chkWinUtil       = $window.FindName('ChkWinUtil')
$chkPolicies      = $window.FindName('ChkPolicies')
$chkProvisioned   = $window.FindName('ChkProvisioned')
$chkNoOneDrive    = $window.FindName('ChkNoOneDrive')
$chkBrowserNoPass = $window.FindName('ChkBrowserNoPass')
$chkClassPower    = $window.FindName('ChkClassPower')
$chkHiber         = $window.FindName('ChkHiber')
$chkProfiles      = $window.FindName('ChkProfiles')
$chkVisuals       = $window.FindName('ChkVisuals')
$chkStaleProfiles = $window.FindName('ChkStaleProfiles')
$chkDefaultWall   = $window.FindName('ChkDefaultWall')
$chkKeyboard      = $window.FindName('ChkKeyboard')
$kbdConfigPanel   = $window.FindName('KbdConfigPanel')
$btnKbdMulti      = $window.FindName('BtnKbdMulti')
$btnKbdDefault    = $window.FindName('BtnKbdDefault')
$chkKbdReplace    = $window.FindName('ChkKbdReplace')
$kbdMultiPopup    = $window.FindName('KbdMultiPopup')
$txtKbdMultiTitle = $window.FindName('TxtKbdMultiTitle')
$kbdMultiList     = $window.FindName('KbdMultiListPanel')
$btnKbdMultiDone  = $window.FindName('BtnKbdMultiDone')
$kbdDefPopup      = $window.FindName('KbdDefPopup')
$txtKbdDefTitle   = $window.FindName('TxtKbdDefTitle')
$kbdDefList       = $window.FindName('KbdDefListPanel')
$chkBrowsers      = $window.FindName('ChkBrowsers')
$chkAppCaches     = $window.FindName('ChkAppCaches')
$chkHistory       = $window.FindName('ChkHistory')
$chkSysClean      = $window.FindName('ChkSysClean')
$chkWinSxS        = $window.FindName('ChkWinSxS')
$chkNetPrint      = $window.FindName('ChkNetPrint')
$chkDomainSync    = $window.FindName('ChkDomainSync')
$chkSfcDism       = $window.FindName('ChkSfcDism')
$chkRestartExp    = $window.FindName('ChkRestartExp')
$chkInventoryCsv  = $window.FindName('ChkInventoryCsv')
$postActPanel     = $window.FindName('PostActPanel')
$txtPostActLabel  = $window.FindName('TxtPostActLabel')
$btnActNone       = $window.FindName('BtnActNone')
$btnActReboot     = $window.FindName('BtnActReboot')
$btnActShutdown   = $window.FindName('BtnActShutdown')
$chkAutoSaveLog   = $window.FindName('ChkAutoSaveLog')
$txtStatus        = $window.FindName('TxtStatus')
$txtTimerStat     = $window.FindName('TxtTimerStat')
$txtProfilesStat  = $window.FindName('TxtProfilesStat')
$txtFreedStat     = $window.FindName('TxtFreedStat')
$prgMain          = $window.FindName('PrgMain')
$txtLogFilterLbl  = $window.FindName('TxtLogFilterLabel')
$btnLogAll        = $window.FindName('BtnLogAll')
$btnLogCompact    = $window.FindName('BtnLogCompact')
$btnLogSummary    = $window.FindName('BtnLogSummary')
$warnCountBadge   = $window.FindName('WarnCountBadge')
$txtWarnCount     = $window.FindName('TxtWarnCount')
$errCountBadge    = $window.FindName('ErrCountBadge')
$txtErrCount      = $window.FindName('TxtErrCount')
$txtLog           = $window.FindName('TxtLog')
$btnStart         = $window.FindName('BtnStart')
$btnStop          = $window.FindName('BtnStop')
$btnAudit         = $window.FindName('BtnAudit')
$btnCopyLog       = $window.FindName('BtnCopyLog')
$btnSaveLog       = $window.FindName('BtnSaveLog')
$btnCancelShut    = $window.FindName('BtnCancelShutdown')
$btnClose         = $window.FindName('BtnClose')

$btnVersion.Content = "v$appVersion"
$allCheckboxes = @(
    $chkRestore, $chkWinUtil, $chkPolicies, $chkProvisioned, $chkNoOneDrive, $chkBrowserNoPass, $chkClassPower, $chkHiber,
    $chkProfiles, $chkVisuals, $chkStaleProfiles, $chkDefaultWall, $chkKeyboard, $chkKbdReplace,
    $chkBrowsers, $chkAppCaches, $chkHistory, $chkSysClean, $chkWinSxS, $chkNetPrint, $chkDomainSync, $chkSfcDism,
    $chkRestartExp, $chkInventoryCsv, $chkAutoSaveLog
)
$allPresets     = @($btnPresetSafe, $btnPresetFull, $btnPresetClean, $btnSavePreset)
$allPostButtons = @($btnActNone, $btnActReboot, $btnActShutdown)

$bc = [System.Windows.Media.BrushConverter]::new()
$brushes = @{
    WaitBg    = $bc.ConvertFromString('#1A1D24'); WaitBd   = $bc.ConvertFromString('#2A2F3A'); WaitFg   = $bc.ConvertFromString('#9CA3AF')
    RunBg     = $bc.ConvertFromString('#172554'); RunBd    = $bc.ConvertFromString('#3B82F6'); RunFg    = $bc.ConvertFromString('#93C5FD')
    DoneBg    = $bc.ConvertFromString('#122B1E'); DoneBd   = $bc.ConvertFromString('#22C55E'); DoneFg   = $bc.ConvertFromString('#86EFAC')
    SkipFg    = $bc.ConvertFromString('#6B7280')
    CancelBg  = $bc.ConvertFromString('#2E1F14'); CancelBd = $bc.ConvertFromString('#F59E0B'); CancelFg = $bc.ConvertFromString('#FCD34D')
    BlueAct   = $bc.ConvertFromString('#2563EB'); AmberAct = $bc.ConvertFromString('#D97706'); RedAct   = $bc.ConvertFromString('#DC2626')
    White     = $bc.ConvertFromString('#FFFFFF'); Transp   = [System.Windows.Media.Brushes]::Transparent
    LocalBg   = $bc.ConvertFromString('#172033'); LocalBd  = $bc.ConvertFromString('#2B3F66'); LocalDot = $bc.ConvertFromString('#60A5FA'); LocalFg = $bc.ConvertFromString('#93C5FD')
    LogErr    = $bc.ConvertFromString('#F87171')
    LogWarn   = $bc.ConvertFromString('#FBBF24')
    LogOk     = $bc.ConvertFromString('#4ADE80')
    LogHead   = $bc.ConvertFromString('#60A5FA')
    LogVerb   = $bc.ConvertFromString('#64748B')
    LogNorm   = $bc.ConvertFromString('#CBD5E1')
    MutedBg   = $bc.ConvertFromString('#141821'); MutedBd  = $bc.ConvertFromString('#242B38'); MutedFg  = $bc.ConvertFromString('#6B7280')
    ErrBg     = $bc.ConvertFromString('#2D1418'); ErrBd    = $bc.ConvertFromString('#EF4444')
}
foreach ($bk in @($brushes.Keys)) {
    try { if ($brushes[$bk].CanFreeze) { $brushes[$bk].Freeze() } } catch {}
}

# Инициализация единого Paragraph внутри FlowDocument для быстрой цветной консоли
$script:logPara = New-Object System.Windows.Documents.Paragraph
$script:logPara.Margin = New-Object System.Windows.Thickness(0)
$txtLog.Document.PagePadding = New-Object System.Windows.Thickness(0)
$txtLog.Document.Blocks.Clear()
[void]$txtLog.Document.Blocks.Add($script:logPara)
$script:warnCount = 0
$script:errCount  = 0

if ($srcMode -ne 'usb') {
    $badgeSource.Background    = $brushes.LocalBg
    $badgeSource.BorderBrush   = $brushes.LocalBd
    $badgeDot.Fill             = $brushes.LocalDot
    $txtSourceBadge.Foreground = $brushes.LocalFg
}

$script:shutSeconds       = 20
$script:shutActive        = $false
$script:activePowerMode   = 'none'
$script:workerPs          = $null
$script:workerHandle      = $null
$script:uiStopwatch       = $null
$script:uiLogEntries      = [System.Collections.Generic.List[object]]::new()
$script:hasCompletedOnce  = $false
$script:cachePs           = $null
$script:cacheHandle       = $null
$script:isCachingWinUtil  = $false

function Update-PostActionVisual {
    $btnActNone.Background     = $brushes.Transp; $btnActNone.Foreground     = $brushes.WaitFg
    $btnActReboot.Background   = $brushes.Transp; $btnActReboot.Foreground   = $brushes.WaitFg
    $btnActShutdown.Background = $brushes.Transp; $btnActShutdown.Foreground = $brushes.WaitFg

    switch ($sync.PostAction) {
        'reboot'   { $btnActReboot.Background   = $brushes.AmberAct; $btnActReboot.Foreground   = $brushes.White }
        'shutdown' { $btnActShutdown.Background = $brushes.RedAct;   $btnActShutdown.Foreground = $brushes.White }
        default    { $btnActNone.Background     = $brushes.BlueAct;  $btnActNone.Foreground     = $brushes.White }
    }
}

function Update-LogFilterVisual {
    $btnLogAll.Background     = $brushes.Transp; $btnLogAll.Foreground     = $brushes.WaitFg
    $btnLogCompact.Background = $brushes.Transp; $btnLogCompact.Foreground = $brushes.WaitFg
    $btnLogSummary.Background = $brushes.Transp; $btnLogSummary.Foreground = $brushes.WaitFg

    switch ($sync.LogFilter) {
        'compact' { $btnLogCompact.Background = $brushes.BlueAct; $btnLogCompact.Foreground = $brushes.White }
        'summary' { $btnLogSummary.Background = $brushes.BlueAct; $btnLogSummary.Foreground = $brushes.White }
        default   { $btnLogAll.Background     = $brushes.BlueAct; $btnLogAll.Foreground     = $brushes.White }
    }
}

function Test-LogEntryVisible($entry) {
    switch ($sync.LogFilter) {
        'compact' { return (-not $entry.Verbose) }
        'summary' { return ([bool]$entry.Summary) }
        default   { return $true }
    }
}

function Get-LogEntryBrush($entry) {
    if ($entry.Verbose) { return $brushes.LogVerb }
    $txt = $entry.Text
    if ($txt -match '\[ERROR\]') { return $brushes.LogErr }
    if ($txt -match '\[WARN\]|\[SKIP\]|\[CANCEL\]|^\[\d{2}:\d{2}:\d{2}\]\s+-\s+(Missing|Не задано):') { return $brushes.LogWarn }
    if ($txt -match '\[OK\]|\[VERIFIED\]|^\[\d{2}:\d{2}:\d{2}\]\s+(Готово!|Done!)') { return $brushes.LogOk }
    if ($txt -match '^\[\d{2}:\d{2}:\d{2}\]\s+(===|---|\[\d/\d\]|\[Audit\]|\[Аудит\]|\[UPDATE\])') { return $brushes.LogHead }
    return $brushes.LogNorm
}

function Update-LogCounters {
    $txtWarnCount.Text = "WARN: $($script:warnCount)"
    $txtErrCount.Text  = "ERR: $($script:errCount)"

    if ($script:warnCount -gt 0) {
        $warnCountBadge.Background  = $brushes.CancelBg
        $warnCountBadge.BorderBrush = $brushes.CancelBd
        $txtWarnCount.Foreground    = $brushes.LogWarn
    } else {
        $warnCountBadge.Background  = $brushes.MutedBg
        $warnCountBadge.BorderBrush = $brushes.MutedBd
        $txtWarnCount.Foreground    = $brushes.MutedFg
    }

    if ($script:errCount -gt 0) {
        $errCountBadge.Background  = $brushes.ErrBg
        $errCountBadge.BorderBrush = $brushes.ErrBd
        $txtErrCount.Foreground    = $brushes.LogErr
    } else {
        $errCountBadge.Background  = $brushes.MutedBg
        $errCountBadge.BorderBrush = $brushes.MutedBd
        $txtErrCount.Foreground    = $brushes.MutedFg
    }
}

function Register-LogCounters($entry) {
    if ($entry.Verbose) { return $false }
    if ($entry.Text -match '\[ERROR\]') {
        $script:errCount++
        return $true
    } elseif ($entry.Text -match '\[WARN\]') {
        $script:warnCount++
        return $true
    }
    return $false
}

function Append-ColoredLogEntry($entry) {
    $run = New-Object System.Windows.Documents.Run("$($entry.Text)`n")
    $run.Foreground = Get-LogEntryBrush $entry
    [void]$script:logPara.Inlines.Add($run)
}

function Get-VisibleLogText {
    $sb = [System.Text.StringBuilder]::new()
    foreach ($e in $script:uiLogEntries) {
        if (Test-LogEntryVisible $e) {
            [void]$sb.AppendLine($e.Text)
        }
    }
    return $sb.ToString()
}

function Render-LogFromFilter {
    $script:logPara.Inlines.Clear()
    foreach ($e in $script:uiLogEntries) {
        if (Test-LogEntryVisible $e) {
            Append-ColoredLogEntry $e
        }
    }
    $txtLog.ScrollToEnd()
}

function Add-UiLogLine([string]$msg, [bool]$IsSummary = $true) {
    $ts   = (Get-Date).ToString('HH:mm:ss')
    $line = "[$ts] $msg"
    $sync.LogAll.Enqueue($line)
    $entry = [pscustomobject]@{ Text = $line; Verbose = $false; Summary = $IsSummary }
    $script:uiLogEntries.Add($entry)
    if (Register-LogCounters $entry) { Update-LogCounters }
    if (Test-LogEntryVisible $entry) {
        Append-ColoredLogEntry $entry
        $txtLog.ScrollToEnd()
    }
}


$script:kbdMultiChecks    = @{}
$script:kbdMultiClosedAt  = [DateTime]::MinValue
$script:kbdDefClosedAt    = [DateTime]::MinValue
$script:updatingKbdUi     = $false

function Get-KbdDisplayName($spec) {
    if ($sync.Lang -eq 'RU') { return $spec.NameRU }
    return $spec.NameEN
}

function Update-KbdUiSummary {
    $t = $L[$sync.Lang]
    $selIds = @($sync.KbdLayouts | Where-Object { $kbdById.ContainsKey($_) })
    if ($selIds.Count -eq 0) {
        $selIds = @('en-us')
        $sync.KbdLayouts = $selIds
    }
    if ($selIds -notcontains $sync.KbdDefault) {
        $sync.KbdDefault = $selIds[0]
    }

    # Строка выбранных языков (если больше 3 — компактный суффикс +N)
    $shorts = @($selIds | ForEach-Object { $kbdById[$_].Short })
    if ($shorts.Count -gt 3) {
        $summaryStr = ($shorts[0..2] -join ', ') + " +$($shorts.Count - 3)"
    } else {
        $summaryStr = $shorts -join ', '
    }
    $btnKbdMulti.Content = [string]::Format($t.KbdMultiFmt, $summaryStr)

    $defSpec = $kbdById[$sync.KbdDefault]
    $btnKbdDefault.Content = [string]::Format($t.KbdDefaultFmt, (Get-KbdDisplayName $defSpec))
    $kbdConfigPanel.Visibility = if ([bool]$chkKeyboard.IsChecked) { 'Visible' } else { 'Collapsed' }

    # Синхронизируем галочки внутри Popup
    $script:updatingKbdUi = $true
    try {
        foreach ($sp in $kbdCatalog) {
            if ($script:kbdMultiChecks.ContainsKey($sp.Id)) {
                $cb = $script:kbdMultiChecks[$sp.Id]
                $cb.IsChecked = ($selIds -contains $sp.Id)
                $cb.Content   = "$(Get-KbdDisplayName $sp) [$($sp.Short)]"
            }
        }
    } finally {
        $script:updatingKbdUi = $false
    }
}

function Rebuild-KbdDefaultPopupList {
    $kbdDefList.Children.Clear()
    $selIds = @($sync.KbdLayouts | Where-Object { $kbdById.ContainsKey($_) })
    foreach ($id in $selIds) {
        $sp    = $kbdById[$id]
        $isDef = ($id -eq $sync.KbdDefault)
        $btn   = New-Object System.Windows.Controls.Button
        $btn.Style                       = $window.Resources['SegButton']
        $btn.HorizontalContentAlignment  = [System.Windows.HorizontalAlignment]::Left
        $btn.Padding                     = New-Object System.Windows.Thickness(10, 5, 10, 5)
        $btn.Margin                      = New-Object System.Windows.Thickness(0, 1, 0, 1)
        $btn.FontSize                    = 12
        $btn.Tag                         = $id
        $prefix                          = if ($isDef) { '●  ' } else { '○  ' }
        $btn.Content                     = "$prefix$(Get-KbdDisplayName $sp) [$($sp.Short)]"
        if ($isDef) {
            $btn.Background = $brushes.DoneBg
            $btn.Foreground = $brushes.DoneFg
        } else {
            $btn.Background = $brushes.Transp
            $btn.Foreground = $brushes.White
        }
        $btn.Add_Click({
            param($s, $e)
            $chosenId = [string]$s.Tag
            if ($chosenId -and $kbdById.ContainsKey($chosenId)) {
                $sync.KbdDefault = $chosenId
                Update-KbdUiSummary
            }
            $kbdDefPopup.IsOpen = $false
        })
        [void]$kbdDefList.Children.Add($btn)
    }
}

# Создаём список чекбоксов популярных языков внутри Popup 1
$compactCbStyle = $window.Resources['CompactCheckBox']
foreach ($sp in $kbdCatalog) {
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Style   = $compactCbStyle
    $cb.Margin  = New-Object System.Windows.Thickness(2, 3.5, 2, 3.5)
    $cb.FontSize = 12
    $cb.Tag     = $sp.Id
    $cb.Content = "$(Get-KbdDisplayName $sp) [$($sp.Short)]"

    $onToggle = {
        param($s, $e)
        if ($script:updatingKbdUi) { return }
        $newSel = [System.Collections.Generic.List[string]]::new()
        foreach ($itemC in $kbdCatalog) {
            if ($script:kbdMultiChecks.ContainsKey($itemC.Id) -and [bool]$script:kbdMultiChecks[$itemC.Id].IsChecked) {
                $newSel.Add($itemC.Id)
            }
        }
        # Не позволяем снять абсолютно все языки (минимум 1 остаётся выбран)
        if ($newSel.Count -eq 0) {
            $script:updatingKbdUi = $true
            $s.IsChecked = $true
            $script:updatingKbdUi = $false
            return
        }
        $sync.KbdLayouts = $newSel.ToArray()
        if ($newSel -notcontains $sync.KbdDefault) {
            $sync.KbdDefault = $newSel[0]
        }
        Update-KbdUiSummary
    }
    $cb.Add_Checked($onToggle)
    $cb.Add_Unchecked($onToggle)

    $script:kbdMultiChecks[$sp.Id] = $cb
    [void]$kbdMultiList.Children.Add($cb)
}

$chkKeyboard.Add_Checked({   $sync.OptKeyboard = $true;  Update-KbdUiSummary })
$chkKeyboard.Add_Unchecked({ $sync.OptKeyboard = $false; $kbdMultiPopup.IsOpen = $false; $kbdDefPopup.IsOpen = $false; Update-KbdUiSummary })
$kbdMultiPopup.Add_Closed({  $script:kbdMultiClosedAt = [DateTime]::UtcNow })
$kbdDefPopup.Add_Closed({    $script:kbdDefClosedAt   = [DateTime]::UtcNow })
$btnKbdMultiDone.Add_Click({ $kbdMultiPopup.IsOpen = $false })

$btnKbdMulti.Add_Click({
    if ($sync.IsRunning) { return }
    if (([DateTime]::UtcNow - $script:kbdMultiClosedAt).TotalMilliseconds -lt 250) { return }
    $kbdDefPopup.IsOpen   = $false
    Update-KbdUiSummary
    $kbdMultiPopup.IsOpen = $true
})

$btnKbdDefault.Add_Click({
    if ($sync.IsRunning) { return }
    if (([DateTime]::UtcNow - $script:kbdDefClosedAt).TotalMilliseconds -lt 250) { return }
    $kbdMultiPopup.IsOpen = $false
    Rebuild-KbdDefaultPopupList
    $kbdDefPopup.IsOpen   = $true
})

function Sync-CheckboxesFromState {
    $chkRestore.IsChecked     = [bool]$sync.OptRestore
    $chkWinUtil.IsChecked     = [bool]$sync.OptWinUtil
    $chkPolicies.IsChecked    = [bool]$sync.OptPolicies
    $chkProvisioned.IsChecked = [bool]$sync.OptProvisioned
    $chkNoOneDrive.IsChecked    = [bool]$sync.OptRemoveOneDrive
    $chkBrowserNoPass.IsChecked = [bool]$sync.OptBrowserNoPass
    $chkClassPower.IsChecked    = [bool]$sync.OptClassPower
    $chkHiber.IsChecked         = [bool]$sync.OptHiber
    $chkProfiles.IsChecked      = [bool]$sync.OptProfiles
    $chkVisuals.IsChecked       = [bool]$sync.OptVisuals
    $chkStaleProfiles.IsChecked = [bool]$sync.OptStaleProfiles
    $chkDefaultWall.IsChecked = [bool]$sync.OptDefaultWallpaper
    $chkKeyboard.IsChecked    = [bool]$sync.OptKeyboard
    $chkKbdReplace.IsChecked  = [bool]$sync.OptKbdReplace
    Update-KbdUiSummary
    $chkBrowsers.IsChecked     = [bool]$sync.OptBrowsers
    $chkAppCaches.IsChecked    = [bool]$sync.OptAppCaches
    $chkHistory.IsChecked      = [bool]$sync.OptHistory
    $chkSysClean.IsChecked     = [bool]$sync.OptSysClean
    $chkWinSxS.IsChecked       = [bool]$sync.OptWinSxS
    $chkNetPrint.IsChecked     = [bool]$sync.OptNetPrint
    $chkDomainSync.IsChecked   = [bool]$sync.OptDomainSync
    $chkSfcDism.IsChecked      = [bool]$sync.OptSfcDism
    $chkRestartExp.IsChecked   = [bool]$sync.OptRestartExplorer
    $chkInventoryCsv.IsChecked = [bool]$sync.OptInventoryCsv
    $chkAutoSaveLog.IsChecked  = [bool]$sync.OptAutoSaveLog
    Update-PostActionVisual
    Update-LogFilterVisual
}

function Read-CheckboxesToState {
    $sync.OptRestore         = [bool]$chkRestore.IsChecked
    $sync.OptWinUtil         = [bool]$chkWinUtil.IsChecked
    $sync.OptPolicies        = [bool]$chkPolicies.IsChecked
    $sync.OptProvisioned     = [bool]$chkProvisioned.IsChecked
    $sync.OptRemoveOneDrive   = [bool]$chkNoOneDrive.IsChecked
    $sync.OptBrowserNoPass    = [bool]$chkBrowserNoPass.IsChecked
    $sync.OptClassPower       = [bool]$chkClassPower.IsChecked
    $sync.OptHiber            = [bool]$chkHiber.IsChecked
    $sync.OptProfiles         = [bool]$chkProfiles.IsChecked
    $sync.OptVisuals          = [bool]$chkVisuals.IsChecked
    $sync.OptStaleProfiles    = [bool]$chkStaleProfiles.IsChecked
    $sync.OptDefaultWallpaper = [bool]$chkDefaultWall.IsChecked
    $sync.OptKeyboard         = [bool]$chkKeyboard.IsChecked
    $sync.OptKbdReplace       = [bool]$chkKbdReplace.IsChecked
    $sync.OptBrowsers        = [bool]$chkBrowsers.IsChecked
    $sync.OptAppCaches       = [bool]$chkAppCaches.IsChecked
    $sync.OptHistory         = [bool]$chkHistory.IsChecked
    $sync.OptSysClean        = [bool]$chkSysClean.IsChecked
    $sync.OptWinSxS          = [bool]$chkWinSxS.IsChecked
    $sync.OptNetPrint        = [bool]$chkNetPrint.IsChecked
    $sync.OptDomainSync      = [bool]$chkDomainSync.IsChecked
    $sync.OptSfcDism         = [bool]$chkSfcDism.IsChecked
    $sync.OptRestartExplorer = [bool]$chkRestartExp.IsChecked
    $sync.OptInventoryCsv    = [bool]$chkInventoryCsv.IsChecked
    $sync.OptAutoSaveLog     = [bool]$chkAutoSaveLog.IsChecked
    $sync.OptShutdown        = ($sync.PostAction -eq 'shutdown')
}

function Set-ControlsEnabled([bool]$Enabled) {
    foreach ($c in $allCheckboxes)  { $c.IsEnabled = $Enabled }
    foreach ($p in $allPresets)     { $p.IsEnabled = $Enabled }
    foreach ($b in $allPostButtons) { $b.IsEnabled = $Enabled }
    $btnKbdMulti.IsEnabled     = $Enabled
    $btnKbdDefault.IsEnabled   = $Enabled
    $btnStart.IsEnabled        = $Enabled
    $btnAudit.IsEnabled        = $Enabled
    $btnCacheWinUtil.IsEnabled = $Enabled -and (-not $script:isCachingWinUtil)
    if (-not $Enabled) {
        $kbdMultiPopup.IsOpen = $false
        $kbdDefPopup.IsOpen   = $false
    }
}

function Stop-ActiveChildProcess {
    $p = $sync.ActiveProc
    if ($p) {
        try {
            if (-not $p.HasExited) {
                $tk = New-Object System.Diagnostics.ProcessStartInfo
                $tk.FileName        = 'taskkill.exe'
                $tk.Arguments       = "/T /F /PID $($p.Id)"
                $tk.WindowStyle     = [System.Diagnostics.ProcessWindowStyle]::Hidden
                $tk.CreateNoWindow  = $true
                $tk.UseShellExecute = $false
                $tp = [System.Diagnostics.Process]::Start($tk)
                if ($tp) { $tp.WaitForExit(3000) | Out-Null }
                if (-not $p.HasExited) { $p.Kill() }
            }
        } catch {}
    }
}

function Invoke-CompletionNotify([bool]$IsWarning) {
    try {
        if ($IsWarning) {
            [System.Media.SystemSounds]::Exclamation.Play()
        } else {
            [System.Media.SystemSounds]::Asterisk.Play()
        }
    } catch {}
    try {
        if ('AutoDebloaterNative' -as [type]) {
            $helper = New-Object System.Windows.Interop.WindowInteropHelper($window)
            if ($helper.Handle -ne [IntPtr]::Zero) {
                [AutoDebloaterNative]::FlashTaskbar($helper.Handle)
            }
        }
    } catch {}
}

function Invoke-GuiAutoSaveLog {
    $t = $L[$sync.Lang]

    if ([bool]$chkInventoryCsv.IsChecked -and $sync.InvRecord) {
        $csvOut = $null
        if ($srcPath -and (Test-Path -LiteralPath $srcPath)) {
            $csvOut = Write-InventoryCsvRow -TargetDir $srcPath -Rec $sync.InvRecord
        }
        if ($csvOut) {
            Add-UiLogLine ([string]::Format($t.LogInvSaved, $csvOut)) $true
        } else {
            Add-UiLogLine $t.LogInvSkip $true
        }
    }

    if (-not [bool]$chkAutoSaveLog.IsChecked) { return }
    $runLines = $sync.RunLog.ToArray()
    if (-not $runLines -or $runLines.Length -eq 0) { $runLines = $sync.LogAll.ToArray() }
    if (-not $runLines -or $runLines.Length -eq 0) { return }
    if ($srcPath -and (Test-Path -LiteralPath $srcPath)) {
        try {
            $logsDir  = Join-Path $srcPath 'Logs'
            if (-not (Test-Path -LiteralPath $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }
            $fileName = "AutoDebloaterUI_v${appVersion}_${pcName}_$((Get-Date).ToString('yyyyMMdd_HHmmss')).txt"
            $fullOut  = Join-Path $logsDir $fileName
            [System.IO.File]::WriteAllLines($fullOut, $runLines, [System.Text.UTF8Encoding]::new($true))
            Add-UiLogLine ([string]::Format($t.LogAutoLogOk, $fullOut)) $true
            return
        } catch {}
    }
    Add-UiLogLine $t.LogAutoLogSkip $true
}

function Set-StepVisual($box, $lbl, $state) {
    $t = $L[$sync.Lang]
    switch ($state) {
        'wait'   { $box.Background = $brushes.WaitBg;   $box.BorderBrush = $brushes.WaitBd;   $lbl.Foreground = $brushes.WaitFg;   $lbl.Text = $t.StateWait }
        'run'    { $box.Background = $brushes.RunBg;    $box.BorderBrush = $brushes.RunBd;    $lbl.Foreground = $brushes.RunFg;    $lbl.Text = $t.StateRun }
        'done'   { $box.Background = $brushes.DoneBg;   $box.BorderBrush = $brushes.DoneBd;   $lbl.Foreground = $brushes.DoneFg;   $lbl.Text = $t.StateDone }
        'skip'   { $box.Background = $brushes.WaitBg;   $box.BorderBrush = $brushes.WaitBd;   $lbl.Foreground = $brushes.SkipFg;   $lbl.Text = $t.StateSkip }
        'cancel' { $box.Background = $brushes.CancelBg; $box.BorderBrush = $brushes.CancelBd; $lbl.Foreground = $brushes.CancelFg; $lbl.Text = $t.StateCancel }
    }
}

$script:uiCache = @{ Status = ''; Timer = ''; Prof = ''; Freed = ''; S1 = ''; S2 = ''; S3 = ''; S4 = '' }

function Update-DynamicLabels {
    $t = $L[$sync.Lang]

    $tpl = $t[$sync.StatusKey]
    if ($tpl) {
        $newSt = if ($sync.StatusArgs -and $sync.StatusArgs.Count -gt 0) { [string]::Format($tpl, $sync.StatusArgs) } else { $tpl }
        if ($newSt -ne $script:uiCache.Status) { $txtStatus.Text = $newSt; $script:uiCache.Status = $newSt }
    }

    $newTm = if ($script:uiStopwatch) {
        $el = $script:uiStopwatch.Elapsed
        [string]::Format($t.StatTime, ('{0:00}:{1:00}' -f [int][math]::Floor($el.TotalMinutes), $el.Seconds))
    } else {
        [string]::Format($t.StatTime, '00:00')
    }
    if ($newTm -ne $script:uiCache.Timer) { $txtTimerStat.Text = $newTm; $script:uiCache.Timer = $newTm }

    $newPr = if ($sync.ProfilesTotal -gt 0) {
        [string]::Format($t.StatProfiles, "$($sync.ProfilesDone) / $($sync.ProfilesTotal)")
    } else {
        [string]::Format($t.StatProfiles, '—')
    }
    if ($newPr -ne $script:uiCache.Prof) { $txtProfilesStat.Text = $newPr; $script:uiCache.Prof = $newPr }

    $newFr = if ($sync.FreedMB -ge 0) {
        $valStr = if ($sync.FreedMB -ge 1024) { "~$([math]::Round(($sync.FreedMB / 1024), 2)) $($t.UnitGB)" } else { "~$($sync.FreedMB) $($t.UnitMB)" }
        [string]::Format($t.StatFreed, $valStr)
    } else {
        [string]::Format($t.StatFreed, '—')
    }
    if ($newFr -ne $script:uiCache.Freed) { $txtFreedStat.Text = $newFr; $script:uiCache.Freed = $newFr }

    $k1 = "$($sync.Lang):$($sync.Step1)"; if ($k1 -ne $script:uiCache.S1) { Set-StepVisual $step1Box $step1State $sync.Step1; $script:uiCache.S1 = $k1 }
    $k2 = "$($sync.Lang):$($sync.Step2)"; if ($k2 -ne $script:uiCache.S2) { Set-StepVisual $step2Box $step2State $sync.Step2; $script:uiCache.S2 = $k2 }
    $k3 = "$($sync.Lang):$($sync.Step3)"; if ($k3 -ne $script:uiCache.S3) { Set-StepVisual $step3Box $step3State $sync.Step3; $script:uiCache.S3 = $k3 }
    $k4 = "$($sync.Lang):$($sync.Step4)"; if ($k4 -ne $script:uiCache.S4) { Set-StepVisual $step4Box $step4State $sync.Step4; $script:uiCache.S4 = $k4 }
}

function Apply-Language($lang) {
    $sync.Lang = $lang
    $t = $L[$lang]
    foreach ($uk in @($script:uiCache.Keys)) { $script:uiCache[$uk] = '' }

    $window.Title = "$($t.Title) v$appVersion"
    $cfgStr = if ($sync.HasConfig) { $t.CfgAuto } else { $t.CfgInter }
    if ($sync.HasLocalWinUtil) { $cfgStr += $t.CfgLocalTag }
    $txtConfigStatus.Text = $cfgStr
    $txtSysInfo.Text      = [string]::Format($t.SysInfoFmt, $pcName, $osShortName, $osBuild, $sysDrive, $freeGBStart)

    $btnCacheWinUtil.Content = if ($script:isCachingWinUtil) { $t.BtnCachingWU } else { $t.BtnCacheWinUtil }
    $btnCacheWinUtil.ToolTip = $t.TipCacheWinUtil
    $btnRestartExp.Content   = $t.BtnRestartExp
    $btnRestartExp.ToolTip   = $t.TipBtnRestExp
    $btnSysRestore.Content   = $t.BtnSysRestore
    $btnSysRestore.ToolTip   = $t.TipBtnSysRest
    $btnOpenFolder.Content   = $t.BtnOpenFolder
    $btnOpenFolder.ToolTip   = $t.TipBtnOpenFold
    $btnVersion.ToolTip      = $t.TipVersionCheck

    switch ($srcMode) {
        'usb'     { $txtSourceBadge.Text = $t.BadgeUsb }
        'network' { $txtSourceBadge.Text = $t.BadgeNet }
        default   { $txtSourceBadge.Text = $t.BadgeLocal }
    }

    if ($lang -eq 'RU') {
        $btnLangRU.Background = $brushes.BlueAct; $btnLangRU.Foreground = $brushes.White
        $btnLangEN.Background = $brushes.Transp;  $btnLangEN.Foreground = $brushes.WaitFg
    } else {
        $btnLangEN.Background = $brushes.BlueAct; $btnLangEN.Foreground = $brushes.White
        $btnLangRU.Background = $brushes.Transp;  $btnLangRU.Foreground = $brushes.WaitFg
    }

    $step1Title.Text        = $t.Step1Title
    $step2Title.Text        = $t.Step2Title
    $step3Title.Text        = $t.Step3Title
    $step4Title.Text        = $t.Step4Title
    $txtOptionsHeader.Text  = $t.OptHeader
    $txtOptionsHint.Text    = $t.OptHint

    $btnPresetSafe.Content  = $t.PresetSafe
    $btnPresetFull.Content  = $t.PresetFull
    $btnPresetClean.Content = $t.PresetClean
    $btnSavePreset.Content  = $t.BtnSavePreset

    $chkRestore.Content     = $t.ChkRestore
    $chkWinUtil.Content     = $t.ChkWinUtil
    $chkPolicies.Content    = $t.ChkPolicies
    $chkProvisioned.Content = $t.ChkProvisioned
    $chkNoOneDrive.Content    = $t.ChkNoOneDrive
    $chkBrowserNoPass.Content = $t.ChkBrowserNoPass
    $chkClassPower.Content    = $t.ChkClassPower
    $chkHiber.Content         = $t.ChkHiber
    $chkProfiles.Content      = $t.ChkProfiles
    $chkVisuals.Content       = $t.ChkVisuals
    $chkStaleProfiles.Content = $t.ChkStaleProfiles
    $chkDefaultWall.Content   = $t.ChkDefaultWall
    $chkKeyboard.Content      = $t.ChkKeyboard
    $chkKbdReplace.Content    = $t.ChkKbdReplace
    $txtKbdMultiTitle.Text    = $t.KbdMultiTitle
    $txtKbdDefTitle.Text      = $t.KbdDefTitle
    $btnKbdMultiDone.Content  = $t.KbdPopupDone
    Update-KbdUiSummary
    $chkBrowsers.Content    = $t.ChkBrowsers
    $chkAppCaches.Content   = $t.ChkAppCaches
    $chkHistory.Content     = $t.ChkHistory
    $chkSysClean.Content    = $t.ChkSysClean
    $chkWinSxS.Content      = $t.ChkWinSxS
    $chkNetPrint.Content    = $t.ChkNetPrint
    $chkDomainSync.Content  = $t.ChkDomainSync
    $chkSfcDism.Content     = $t.ChkSfcDism
    $chkRestartExp.Content  = $t.ChkRestartExp

    $chkRestore.ToolTip     = $t.TipRestore
    $chkWinUtil.ToolTip     = $t.TipWinUtil
    $chkPolicies.ToolTip    = $t.TipPolicies
    $chkProvisioned.ToolTip = $t.TipProvisioned
    $chkNoOneDrive.ToolTip    = $t.TipNoOneDrive
    $chkBrowserNoPass.ToolTip = $t.TipBrowserNoPass
    $chkClassPower.ToolTip    = $t.TipClassPower
    $chkHiber.ToolTip         = $t.TipHiber
    $chkProfiles.ToolTip      = $t.TipProfiles
    $chkVisuals.ToolTip       = $t.TipVisuals
    $chkStaleProfiles.ToolTip = $t.TipStaleProfiles
    $chkDefaultWall.ToolTip = $t.TipDefaultWall
    $chkKeyboard.ToolTip    = $t.TipKeyboard
    $chkKbdReplace.ToolTip  = $t.TipKbdReplace
    $chkBrowsers.ToolTip    = $t.TipBrowsers
    $chkAppCaches.ToolTip   = $t.TipAppCaches
    $chkHistory.ToolTip     = $t.TipHistory
    $chkSysClean.ToolTip    = $t.TipSysClean
    $chkWinSxS.ToolTip      = $t.TipWinSxS
    $chkNetPrint.ToolTip    = $t.TipNetPrint
    $chkDomainSync.ToolTip  = $t.TipDomainSync
    $chkSfcDism.ToolTip     = $t.TipSfcDism
    $chkRestartExp.ToolTip  = $t.TipRestartExp

    $txtPostActLabel.Text   = $t.PostActLabel
    $postActPanel.ToolTip   = $t.TipPostAction
    $btnActNone.Content     = $t.PostActNone
    $btnActReboot.Content   = $t.PostActReboot
    $btnActShutdown.Content = $t.PostActShutdown
    $chkInventoryCsv.Content = $t.ChkInventoryCsv
    $chkInventoryCsv.ToolTip = $t.TipInventoryCsv
    $chkAutoSaveLog.Content  = $t.ChkAutoSaveLog
    $chkAutoSaveLog.ToolTip  = $t.TipAutoSaveLog

    $txtLogFilterLbl.Text   = $t.LogFilterLabel
    $btnLogAll.Content      = $t.LogFilterAll
    $btnLogCompact.Content  = $t.LogFilterCompact
    $btnLogSummary.Content  = $t.LogFilterSummary
    $warnCountBadge.ToolTip = $t.TipWarnCount
    $errCountBadge.ToolTip  = $t.TipErrCount

    $btnCopyLog.Content     = $t.BtnCopyLog
    $btnSaveLog.Content     = $t.BtnSaveLog
    $btnClose.Content       = $t.BtnClose
    $btnStop.Content        = if ($sync.CancelRequested) { $t.BtnStopping } else { $t.BtnStop }

    if ($sync.IsRunning -and $sync.IsAuditMode) {
        $btnAudit.Content = $t.BtnAuditing
        $btnStart.Content = if ($script:hasCompletedOnce) { $t.BtnRunAgain } else { $t.BtnStart }
    } elseif ($sync.IsRunning) {
        $btnStart.Content = $t.BtnRunning
        $btnAudit.Content = $t.BtnAudit
    } elseif ($script:hasCompletedOnce) {
        $btnStart.Content = $t.BtnRunAgain
        $btnAudit.Content = $t.BtnAudit
    } else {
        $btnStart.Content = $t.BtnStart
        $btnAudit.Content = $t.BtnAudit
    }

    if ($script:shutActive) {
        $cKey = if ($script:activePowerMode -eq 'reboot') { 'BtnCancelReboot' } else { 'BtnCancelShut' }
        $btnCancelShut.Content = [string]::Format($t[$cKey], $script:shutSeconds)
    }

    if ($script:availableUpdate -and $script:availableUpdate.Available) {
        $btnUpdateBadge.Content = [string]::Format($t.UpdBadge, $script:availableUpdate.Tag)
    }

    Update-DynamicLabels
}

$pollTimer = New-Object System.Windows.Threading.DispatcherTimer
$pollTimer.Interval = [TimeSpan]::FromMilliseconds(150)

$shutTimer = New-Object System.Windows.Threading.DispatcherTimer
$shutTimer.Interval = [TimeSpan]::FromSeconds(1)

$copyTimer = New-Object System.Windows.Threading.DispatcherTimer
$copyTimer.Interval = [TimeSpan]::FromMilliseconds(1600)
$copyTimer.Add_Tick({
    $copyTimer.Stop()
    $btnCopyLog.Content = $L[$sync.Lang].BtnCopyLog
})

$savePresetTimer = New-Object System.Windows.Threading.DispatcherTimer
$savePresetTimer.Interval = [TimeSpan]::FromMilliseconds(1600)
$savePresetTimer.Add_Tick({
    $savePresetTimer.Stop()
    $btnSavePreset.Content = $L[$sync.Lang].BtnSavePreset
})

function Start-BackgroundJob([bool]$AuditOnly) {
    if ($sync.IsRunning -or $script:isUpdatingNow -or $script:shutActive) { return }

    if (-not $AuditOnly) {
        Read-CheckboxesToState
        $anyTask = ($sync.OptRestore -or $sync.OptWinUtil -or $sync.OptPolicies -or $sync.OptProvisioned -or
                    $sync.OptRemoveOneDrive -or $sync.OptBrowserNoPass -or $sync.OptClassPower -or $sync.OptHiber -or
                    $sync.OptProfiles -or $sync.OptVisuals -or $sync.OptStaleProfiles -or $sync.OptDefaultWallpaper -or
                    $sync.OptKeyboard -or $sync.OptBrowsers -or $sync.OptAppCaches -or
                    $sync.OptHistory -or $sync.OptSysClean -or $sync.OptWinSxS -or $sync.OptNetPrint -or
                    $sync.OptDomainSync -or $sync.OptSfcDism -or $sync.OptRestartExplorer -or ($sync.PostAction -ne 'none'))
        if (-not $anyTask) {
            $sync.StatusKey  = 'StNoOpt'
            $sync.StatusArgs = @()
            Update-DynamicLabels
            return
        }
        # Умное подтверждение ТОЛЬКО если реально открыты целевые браузеры/Teams или выбрано удаление профилей
        if (-not $cliAutoStart) {
            $warnParts = [System.Collections.Generic.List[string]]::new()
            $t = $L[$sync.Lang]
            if ($sync.OptBrowsers -or $sync.OptHistory -or $sync.OptAppCaches) {
                $checkProcs = [System.Collections.Generic.List[string]]::new()
                if ($sync.OptBrowsers -or $sync.OptHistory) {
                    foreach ($pn in @('chrome','msedge','brave','opera','vivaldi','browser','firefox')) { $checkProcs.Add($pn) }
                }
                if ($sync.OptAppCaches) {
                    foreach ($pn in @('Teams','ms-teams')) { $checkProcs.Add($pn) }
                }
                $runningApps = @(Get-Process -Name $checkProcs.ToArray() -ErrorAction SilentlyContinue | Select-Object -ExpandProperty ProcessName -Unique | Sort-Object)
                if ($runningApps.Count -gt 0) {
                    $warnParts.Add([string]::Format($t.ConfirmRunApps, ($runningApps -join ', ')))
                }
            }
            if ($sync.OptStaleProfiles) {
                $warnParts.Add([string]::Format($t.ConfirmRunStale, $sync.StaleDays))
            }
            if ($warnParts.Count -gt 0) {
                $msgText = ($warnParts -join "`n`n") + "`n`n" + $t.ConfirmRunAsk
                $ans = [System.Windows.MessageBox]::Show($window, $msgText, $t.ConfirmRunTitle, [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
                if ($ans -ne [System.Windows.MessageBoxResult]::Yes) { return }
            }
        }
        $sync.Step1         = 'wait'
        $sync.Step2         = 'wait'
        $sync.Step3         = 'wait'
        $sync.Step4         = 'wait'
        $sync.ProfilesDone  = 0
        $sync.ProfilesTotal = 0
        $sync.FreedMB       = -1.0
        $sync.IsFinished    = $false
    }

    $sync.RunLog          = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
    $sync.RunWarnCount    = 0
    $sync.RunErrCount     = 0
    $sync.InvRecord       = $null
    $script:warnCount     = 0
    $script:errCount      = 0
    Update-LogCounters
    $sync.IsAuditMode     = $AuditOnly
    $sync.AuditFinished   = $false
    $sync.HasError        = $false
    $sync.CancelRequested = $false
    $sync.WasCancelled    = $false
    $sync.IsRunning       = $true
    $sync.Progress        = 0
    $prgMain.Foreground   = $brushes.RunBd
    $script:uiStopwatch   = [System.Diagnostics.Stopwatch]::StartNew()

    Set-StayAwake $true
    Set-ControlsEnabled $false
    $btnStop.Content    = $L[$sync.Lang].BtnStop
    $btnStop.IsEnabled  = $true
    $btnStop.Visibility = 'Visible'

    if ($AuditOnly) {
        $btnAudit.Content = $L[$sync.Lang].BtnAuditing
    } else {
        $btnStart.Content = $L[$sync.Lang].BtnRunning
    }

    $script:workerPs = [powershell]::Create()
    $null = $script:workerPs.AddScript($workerScript).AddArgument($sync)
    $script:workerHandle = $script:workerPs.BeginInvoke()
    $pollTimer.Start()
}

$pollTimer.Add_Tick({
    $item = $null
    $appended = $false
    $cntChanged = $false
    $drained = 0
    while (($drained -lt 200) -and $sync.LogQueue.TryDequeue([ref]$item)) {
        $drained++
        if ($item -is [string]) {
            $entry = [pscustomobject]@{ Text = $item; Verbose = $false; Summary = $true }
        } else {
            $entry = $item
        }
        $script:uiLogEntries.Add($entry)
        if (Register-LogCounters $entry) { $cntChanged = $true }
        if (Test-LogEntryVisible $entry) {
            Append-ColoredLogEntry $entry
            $appended = $true
        }
    }
    if ($cntChanged) { Update-LogCounters }
    if ($appended) { $txtLog.ScrollToEnd() }

    $prgMain.Value = $sync.Progress
    Update-DynamicLabels

    if ((-not $sync.IsRunning) -and $sync.LogQueue.IsEmpty) {
        $pollTimer.Stop()
        Set-StayAwake $false
        if ($script:uiStopwatch) { $script:uiStopwatch.Stop() }

        if ($script:workerPs) {
            try { $script:workerPs.EndInvoke($script:workerHandle) } catch {}
            $script:workerPs.Dispose()
            $script:workerPs = $null
        }

        $btnStop.Visibility = 'Collapsed'
        $wasAudit = $sync.IsAuditMode

        if ($sync.WasCancelled) {
            $sync.IsAuditMode   = $false
            $prgMain.Foreground = $brushes.CancelBd
            $sync.StatusKey     = 'StCancelled'
            $sync.StatusArgs    = @()
            $btnAudit.Content   = $L[$sync.Lang].BtnAudit
            $btnStart.Content   = if ($script:hasCompletedOnce) { $L[$sync.Lang].BtnRunAgain } else { $L[$sync.Lang].BtnStart }
            Set-ControlsEnabled $true
            Invoke-GuiAutoSaveLog
            Invoke-CompletionNotify $true
            Update-DynamicLabels
        } elseif ($wasAudit -and $sync.AuditFinished) {
            $sync.IsAuditMode   = $false
            $prgMain.Foreground = if ($sync.HasError) { $brushes.CancelBd } else { $brushes.DoneBd }
            $btnAudit.Content   = $L[$sync.Lang].BtnAudit
            $btnStart.Content   = if ($script:hasCompletedOnce) { $L[$sync.Lang].BtnRunAgain } else { $L[$sync.Lang].BtnStart }
            Set-ControlsEnabled $true
            Invoke-GuiAutoSaveLog
            Invoke-CompletionNotify ([bool]$sync.HasError)
            Update-DynamicLabels
        } elseif ($sync.IsFinished) {
            $script:hasCompletedOnce = $true
            $prgMain.Foreground = if ($sync.HasError) { $brushes.CancelBd } else { $brushes.DoneBd }
            $btnStart.Content   = $L[$sync.Lang].BtnRunAgain
            $btnAudit.Content   = $L[$sync.Lang].BtnAudit

            Invoke-GuiAutoSaveLog
            Invoke-CompletionNotify ([bool]$sync.HasError)

            if ($sync.PostAction -eq 'shutdown' -or $sync.PostAction -eq 'reboot') {
                $script:shutActive      = $true
                $script:activePowerMode = $sync.PostAction
                $script:shutSeconds     = 20
                $sync.Step4             = 'run'
                $sync.StatusKey         = if ($sync.PostAction -eq 'reboot') { 'StDoneReboot' } else { 'StDoneShut' }
                $sync.StatusArgs        = @(20)
                $btnClose.Visibility      = 'Collapsed'
                $cKey = if ($sync.PostAction -eq 'reboot') { 'BtnCancelReboot' } else { 'BtnCancelShut' }
                $btnCancelShut.Content    = [string]::Format($L[$sync.Lang][$cKey], 20)
                $btnCancelShut.IsEnabled  = $true
                $btnCancelShut.Visibility = 'Visible'
                Update-DynamicLabels
                if ($sync.PostAction -eq 'reboot') {
                    shutdown /r /t 20 /c "AutoDebloaterUI finished. Rebooting in 20 seconds..."
                } else {
                    shutdown /s /t 20 /c "AutoDebloaterUI finished. Shutting down in 20 seconds..."
                }
                $shutTimer.Start()
            } else {
                $sync.Step4      = 'skip'
                $sync.StatusKey  = 'StDoneStay'
                $sync.StatusArgs = @()
                Set-ControlsEnabled $true
                Update-DynamicLabels
            }
        }
    }
})

$shutTimer.Add_Tick({
    $script:shutSeconds--
    if ($script:shutSeconds -le 3 -and -not $script:cleanupTriggered) {
        Invoke-SelfCleanup
    }
    $isReb = ($script:activePowerMode -eq 'reboot')
    if ($script:shutSeconds -le 0) {
        $shutTimer.Stop()
        $btnCancelShut.IsEnabled = $false
        $sync.Step4      = 'done'
        $sync.StatusKey  = if ($isReb) { 'StRebootNow' } else { 'StShutNow' }
        $sync.StatusArgs = @()
        Update-DynamicLabels
    } else {
        $sync.StatusKey  = if ($isReb) { 'StDoneReboot' } else { 'StDoneShut' }
        $sync.StatusArgs = @($script:shutSeconds)
        $cKey = if ($isReb) { 'BtnCancelReboot' } else { 'BtnCancelShut' }
        $btnCancelShut.Content = [string]::Format($L[$sync.Lang][$cKey], $script:shutSeconds)
        Update-DynamicLabels
    }
})

$btnLangRU.Add_Click({ Apply-Language 'RU' })
$btnLangEN.Add_Click({ Apply-Language 'EN' })

$btnPresetSafe.Add_Click({  if (-not $sync.IsRunning) { Set-SyncPreset 'safe';  Sync-CheckboxesFromState } })
$btnPresetFull.Add_Click({  if (-not $sync.IsRunning) { Set-SyncPreset 'full';  Sync-CheckboxesFromState } })
$btnPresetClean.Add_Click({ if (-not $sync.IsRunning) { Set-SyncPreset 'clean'; Sync-CheckboxesFromState } })

$btnActNone.Add_Click({     if (-not $sync.IsRunning) { $sync.PostAction = 'none';     $sync.OptShutdown = $false; Update-PostActionVisual } })
$btnActReboot.Add_Click({   if (-not $sync.IsRunning) { $sync.PostAction = 'reboot';   $sync.OptShutdown = $false; Update-PostActionVisual } })
$btnActShutdown.Add_Click({ if (-not $sync.IsRunning) { $sync.PostAction = 'shutdown'; $sync.OptShutdown = $true;  Update-PostActionVisual } })

$btnLogAll.Add_Click({     $sync.LogFilter = 'all';     Update-LogFilterVisual; Render-LogFromFilter })
$btnLogCompact.Add_Click({ $sync.LogFilter = 'compact'; Update-LogFilterVisual; Render-LogFromFilter })
$btnLogSummary.Add_Click({ $sync.LogFilter = 'summary'; Update-LogFilterVisual; Render-LogFromFilter })

$btnSavePreset.Add_Click({
    if ($sync.IsRunning) { return }
    Read-CheckboxesToState
    $payload = [ordered]@{
        Lang               = $sync.Lang
        OptRestore         = $sync.OptRestore
        OptWinUtil         = $sync.OptWinUtil
        OptPolicies        = $sync.OptPolicies
        OptProvisioned     = $sync.OptProvisioned
        OptRemoveOneDrive  = $sync.OptRemoveOneDrive
        OptBrowserNoPass   = $sync.OptBrowserNoPass
        OptClassPower      = $sync.OptClassPower
        OptHiber           = $sync.OptHiber
        OptProfiles         = $sync.OptProfiles
        OptVisuals          = $sync.OptVisuals
        OptStaleProfiles    = $sync.OptStaleProfiles
        OptDefaultWallpaper = $sync.OptDefaultWallpaper
        OptKeyboard         = $sync.OptKeyboard
        KbdLayouts          = @($sync.KbdLayouts)
        KbdDefault          = $sync.KbdDefault
        OptKbdReplace       = $sync.OptKbdReplace
        OptBrowsers        = $sync.OptBrowsers
        OptAppCaches       = $sync.OptAppCaches
        OptHistory         = $sync.OptHistory
        OptSysClean        = $sync.OptSysClean
        OptWinSxS          = $sync.OptWinSxS
        OptNetPrint        = $sync.OptNetPrint
        OptDomainSync      = $sync.OptDomainSync
        OptSfcDism         = $sync.OptSfcDism
        OptRestartExplorer = $sync.OptRestartExplorer
        OptInventoryCsv    = $sync.OptInventoryCsv
        OptAutoSaveLog     = $sync.OptAutoSaveLog
        PostAction         = $sync.PostAction
        OptShutdown        = ($sync.PostAction -eq 'shutdown')
        LogFilter          = $sync.LogFilter
    }
    try {
        if (-not $srcPath -or -not (Test-Path -LiteralPath $srcPath)) { throw 'Source path unavailable' }
        $targetFile = Join-Path $srcPath 'settings.json'
        $jsonText   = $payload | ConvertTo-Json -Depth 3
        [System.IO.File]::WriteAllText($targetFile, $jsonText, [System.Text.UTF8Encoding]::new($false))
        $btnSavePreset.Content = $L[$sync.Lang].BtnPresetSaved
        $savePresetTimer.Stop()
        $savePresetTimer.Start()
        $sync.StatusKey  = 'StSettingsSaved'
        $sync.StatusArgs = @()
        Update-DynamicLabels
    } catch {
        $sync.StatusKey  = 'StSettingsErr'
        $sync.StatusArgs = @()
        Update-DynamicLabels
    }
})

$btnStart.Add_Click({ Start-BackgroundJob $false })
$btnAudit.Add_Click({ Start-BackgroundJob $true })

$btnStop.Add_Click({
    if (-not $sync.IsRunning) { return }
    $sync.CancelRequested = $true
    $btnStop.IsEnabled    = $false
    $btnStop.Content      = $L[$sync.Lang].BtnStopping
    $sync.StatusKey       = 'StStopping'
    $sync.StatusArgs      = @()
    Update-DynamicLabels
    Stop-ActiveChildProcess
})

# Быстрые утилиты в верхней инфо-панели
$cacheTimer = New-Object System.Windows.Threading.DispatcherTimer
$cacheTimer.Interval = [TimeSpan]::FromMilliseconds(180)
$cacheTimer.Add_Tick({
    if ($script:cacheHandle -and $script:cacheHandle.IsCompleted) {
        $cacheTimer.Stop()
        $res = $null
        try {
            $res = $script:cachePs.EndInvoke($script:cacheHandle) | Select-Object -First 1
        } catch {
            $res = @{ Success = $false; Error = $_.Exception.Message }
        } finally {
            if ($script:cachePs) { $script:cachePs.Dispose(); $script:cachePs = $null }
            $script:cacheHandle = $null
        }
        $script:isCachingWinUtil   = $false
        $btnCacheWinUtil.Content   = $L[$sync.Lang].BtnCacheWinUtil
        $btnCacheWinUtil.IsEnabled = (-not $sync.IsRunning)
        $t = $L[$sync.Lang]

        if ($res -and $res.Success) {
            $sync.HasLocalWinUtil = $true
            $cfgStr = if ($sync.HasConfig) { $t.CfgAuto } else { $t.CfgInter }
            $txtConfigStatus.Text = $cfgStr + $t.CfgLocalTag
            $sync.StatusKey  = 'StCacheWUOk'
            $sync.StatusArgs = @()
            Add-UiLogLine ([string]::Format($t.LogCacheWUOk, "$($res.Path) ($($res.SizeKB) KB)")) $true
        } else {
            $err = if ($res -and $res.Error) { $res.Error } else { 'Unknown error' }
            $sync.StatusKey  = 'StCacheWUErr'
            $sync.StatusArgs = @($err)
            Add-UiLogLine ([string]::Format($t.LogCacheWUErr, $err)) $true
        }
        Update-DynamicLabels
    }
})

$btnCacheWinUtil.Add_Click({
    if ($script:isCachingWinUtil -or $sync.IsRunning) { return }
    $script:isCachingWinUtil   = $true
    $btnCacheWinUtil.IsEnabled = $false
    $btnCacheWinUtil.Content   = $L[$sync.Lang].BtnCachingWU
    $sync.StatusKey  = 'StCacheWUStart'
    $sync.StatusArgs = @()
    Update-DynamicLabels

    $script:cachePs = [powershell]::Create()
    $null = $script:cachePs.AddScript($winUtilCacheScript).AddArgument($srcPath).AddArgument($workDir).AddArgument($appVersion)
    $script:cacheHandle = $script:cachePs.BeginInvoke()
    $cacheTimer.Start()
})

$btnRestartExp.Add_Click({
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName       = 'powershell.exe'
        $psi.Arguments      = "-NoProfile -WindowStyle Hidden -Command `"Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue; $ok=$false; for($i=0;$i -lt 20;$i++){Start-Sleep -Milliseconds 500; if(Get-Process -Name explorer -ErrorAction SilentlyContinue){$ok=$true; break}}; if(-not $ok){Start-Process 'explorer.exe'}`""
        $psi.WindowStyle    = [System.Diagnostics.ProcessWindowStyle]::Hidden
        $psi.CreateNoWindow = $true
        [System.Diagnostics.Process]::Start($psi) | Out-Null
        $sync.StatusKey  = 'StExpRestarted'
        $sync.StatusArgs = @()
        Update-DynamicLabels
    } catch {}
})

$btnSysRestore.Add_Click({
    try {
        $rstrui = Join-Path $sysRoot 'System32\rstrui.exe'
        if (Test-Path -LiteralPath $rstrui) {
            Start-Process -FilePath $rstrui
        } else {
            Start-Process -FilePath 'rstrui.exe'
        }
    } catch {}
})

$btnOpenFolder.Add_Click({
    if ($srcPath -and (Test-Path -LiteralPath $srcPath)) {
        try { Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$srcPath`"" } catch {}
    } else {
        $sync.StatusKey  = 'StFolderErr'
        $sync.StatusArgs = @()
        Update-DynamicLabels
    }
})

$btnCopyLog.Add_Click({
    $visText = Get-VisibleLogText
    if ($visText) {
        try {
            [System.Windows.Clipboard]::SetText($visText)
            $btnCopyLog.Content = $L[$sync.Lang].BtnCopied
            $copyTimer.Stop()
            $copyTimer.Start()
        } catch {}
    }
})

$btnSaveLog.Add_Click({
    if ($sync.LogAll.Count -eq 0 -and $script:uiLogEntries.Count -eq 0) { return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter   = 'Text files (*.txt)|*.txt|Log files (*.log)|*.log|All files (*.*)|*.*'
    $dlg.FileName = "AutoDebloaterUI_v${appVersion}_${pcName}_$((Get-Date).ToString('yyyyMMdd_HHmmss')).txt"
    if ($dlg.ShowDialog() -eq $true) {
        try {
            $snap = $null
            try { $snap = $sync.LogAll.ToArray() } catch {}
            if ($snap -and $snap.Length -gt 0) {
                [System.IO.File]::WriteAllLines($dlg.FileName, $snap, [System.Text.UTF8Encoding]::new($true))
            } else {
                [System.IO.File]::WriteAllText($dlg.FileName, (Get-VisibleLogText), [System.Text.UTF8Encoding]::new($true))
            }
            $sync.StatusKey  = 'StLogSaved'
            $sync.StatusArgs = @([System.IO.Path]::GetFileName($dlg.FileName))
            Update-DynamicLabels
        } catch {}
    }
})

$btnCancelShut.Add_Click({
    if ($script:shutActive) {
        $shutTimer.Stop()
        $isReb = ($script:activePowerMode -eq 'reboot')
        $script:shutActive      = $false
        $script:activePowerMode = 'none'
        shutdown /a >$null 2>&1
        $sync.Step4      = 'cancel'
        $sync.StatusKey  = if ($isReb) { 'StRebootCancel' } else { 'StShutCancel' }
        $sync.StatusArgs = @()
        Add-UiLogLine ($L[$sync.Lang][$(if ($isReb) { 'LogRebootCancel' } else { 'LogShutCancel' })]) $true
        $btnCancelShut.Visibility = 'Collapsed'
        $btnClose.Visibility      = 'Visible'
        Set-ControlsEnabled $true
        Update-DynamicLabels
    }
})

$btnClose.Add_Click({ $window.Close() })

# ================= АВТООБНОВЛЕНИЕ (GUI-ДИАЛОГ + РУЧНАЯ ПРОВЕРКА) =================
$script:availableUpdate   = $null
$script:updCheckPs        = $null
$script:updCheckHandle    = $null
$script:updDlPs           = $null
$script:updDlHandle       = $null
$script:isUpdatingNow     = $false
$script:manualUpdateCheck = $false

function Show-UpdatePrompt($updInfo) {
    $t = $L[$sync.Lang]
    [xml]$updXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="470" SizeToContent="Height"
        WindowStartupLocation="CenterOwner" ResizeMode="NoResize"
        ShowInTaskbar="False"
        Background="#111318" Foreground="#E5E7EB" FontFamily="Segoe UI">
    <Border Padding="20,18" Background="#111318">
        <StackPanel>
            <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
                <Border Width="26" Height="26" CornerRadius="13" Background="#172554" BorderBrush="#3B82F6" BorderThickness="1" Margin="0,0,10,0">
                    <TextBlock Text="↑" FontSize="14" FontWeight="Bold" Foreground="#60A5FA" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
                <TextBlock x:Name="UpdHeading" Text="..." FontSize="15.5" FontWeight="Bold" Foreground="#F9FAFB" VerticalAlignment="Center"/>
            </StackPanel>

            <Border Background="#1A1D24" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="6" Padding="10,7" Margin="0,0,0,12">
                <TextBlock x:Name="UpdVerLabel" Text="..." FontFamily="Consolas" FontSize="12" FontWeight="SemiBold" Foreground="#86EFAC"/>
            </Border>

            <TextBlock x:Name="UpdBody" Text="..." FontSize="13" Foreground="#E5E7EB" TextWrapping="Wrap" Margin="0,0,0,6"/>
            <TextBlock x:Name="UpdNote" Text="..." FontSize="11.5" Foreground="#9CA3AF" TextWrapping="Wrap" Margin="0,0,0,10"/>

            <CheckBox x:Name="ChkUpdConfig" Content="..." Foreground="#CBD5E1" FontSize="11.5" Margin="0,0,0,16" Cursor="Hand">
                <CheckBox.Template>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                            <Border x:Name="box" Width="15" Height="15" CornerRadius="3.5"
                                    Background="#111318" BorderBrush="#4B5563" BorderThickness="1.5"
                                    Margin="0,0,8,0" VerticalAlignment="Center">
                                <Path x:Name="checkMark" Data="M 2,6.5 L 5,9.5 L 10.5,3"
                                      Stroke="#FFFFFF" StrokeThickness="1.8" StrokeStartLineCap="Round"
                                      StrokeEndLineCap="Round" Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="box" Property="Background" Value="#2563EB"/>
                                <Setter TargetName="box" Property="BorderBrush" Value="#3B82F6"/>
                                <Setter TargetName="checkMark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="box" Property="BorderBrush" Value="#60A5FA"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </CheckBox.Template>
            </CheckBox>

            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                <Button x:Name="BtnUpdNo" Content="No" IsCancel="True" Margin="0,0,8,0"
                        Background="#272C36" Foreground="#E5E7EB" BorderBrush="#374151" BorderThickness="1"
                        Padding="16,7" FontSize="12.5" FontWeight="SemiBold" Cursor="Hand">
                    <Button.Template>
                        <ControlTemplate TargetType="Button">
                            <Border x:Name="bg" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bg" Property="Opacity" Value="0.88"/></Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Button.Template>
                </Button>
                <Button x:Name="BtnUpdYes" Content="Yes" IsDefault="True"
                        Background="#2563EB" Foreground="#FFFFFF" BorderThickness="0"
                        Padding="18,7" FontSize="12.5" FontWeight="SemiBold" Cursor="Hand">
                    <Button.Template>
                        <ControlTemplate TargetType="Button">
                            <Border x:Name="bg" Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                                <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                            </Border>
                            <ControlTemplate.Triggers>
                                <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bg" Property="Opacity" Value="0.88"/></Trigger>
                            </ControlTemplate.Triggers>
                        </ControlTemplate>
                    </Button.Template>
                </Button>
            </StackPanel>
        </StackPanel>
    </Border>
</Window>
'@
    $r   = New-Object System.Xml.XmlNodeReader $updXaml
    $dlg = [System.Windows.Markup.XamlReader]::Load($r)
    $dlg.Owner = $window
    $dlg.Title = $t.UpdTitle

    $dlg.FindName('UpdHeading').Text  = [string]::Format($t.UpdHeading, $updInfo.Tag)
    $dlg.FindName('UpdVerLabel').Text = [string]::Format($t.UpdVerLabel, $appVersion, $updInfo.Tag)
    $dlg.FindName('UpdBody').Text     = $t.UpdBody
    $dlg.FindName('UpdNote').Text     = $t.UpdNote

    $chkUpdCfg = $dlg.FindName('ChkUpdConfig')
    $chkUpdCfg.Content   = $t.UpdChkConfig
    $chkUpdCfg.IsChecked = $false

    $btnYes = $dlg.FindName('BtnUpdYes')
    $btnNo  = $dlg.FindName('BtnUpdNo')
    $btnYes.Content = $t.UpdBtnYes
    $btnNo.Content  = $t.UpdBtnNo

    $btnYes.Add_Click({ $dlg.DialogResult = $true;  $dlg.Close() })
    $btnNo.Add_Click({  $dlg.DialogResult = $false; $dlg.Close() })

    $ok = ($dlg.ShowDialog() -eq $true)
    return @{ Confirmed = $ok; UpdateConfig = [bool]$chkUpdCfg.IsChecked }
}

$updDlTimer = New-Object System.Windows.Threading.DispatcherTimer
$updDlTimer.Interval = [TimeSpan]::FromMilliseconds(180)
$updDlTimer.Add_Tick({
    if ($script:updDlHandle -and $script:updDlHandle.IsCompleted) {
        $updDlTimer.Stop()
        $res = $null
        try {
            $res = $script:updDlPs.EndInvoke($script:updDlHandle) | Select-Object -First 1
        } catch {
            $res = @{ Success = $false; Error = $_.Exception.Message }
        } finally {
            if ($script:updDlPs) { $script:updDlPs.Dispose(); $script:updDlPs = $null }
            $script:updDlHandle = $null
        }

        $prgMain.IsIndeterminate = $false
        $script:isUpdatingNow    = $false
        $t = $L[$sync.Lang]

        if ($res -and $res.Success) {
            $prgMain.Value      = 100
            $prgMain.Foreground = $brushes.DoneBd
            $sync.StatusKey     = 'StUpdDone'
            $sync.StatusArgs    = @($script:availableUpdate.Tag)
            Update-DynamicLabels
            Add-UiLogLine ([string]::Format($t.LogUpdOk, $res.Path)) $true
            if ($res.ConfigUpdated) {
                Add-UiLogLine ([string]::Format($t.LogUpdCfgOk, $script:availableUpdate.Tag)) $true
            }

            $script:skipSelfCleanup = $true
            $escTarget = $res.Path.Replace("'", "''")
            $escCliArg = if ($cliRaw) { $cliRaw.Replace("'", "''") } else { '' }
            $relaunchCmd = if ($escCliArg) {
                "Start-Sleep -Milliseconds 900; Start-Process -FilePath '$escTarget' -ArgumentList '$escCliArg'"
            } else {
                "Start-Sleep -Milliseconds 900; Start-Process -FilePath '$escTarget'"
            }
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName       = 'powershell.exe'
            $psi.Arguments      = "-NoProfile -WindowStyle Hidden -Command `"$relaunchCmd`""
            $psi.WindowStyle    = [System.Diagnostics.ProcessWindowStyle]::Hidden
            $psi.CreateNoWindow = $true
            [System.Diagnostics.Process]::Start($psi) | Out-Null
            $window.Close()
        } else {
            $errText = if ($res -and $res.Error) { $res.Error } else { 'Unknown error' }
            $prgMain.Value      = 0
            $prgMain.Foreground = $brushes.RunBd
            $sync.StatusKey     = 'StUpdFailed'
            $sync.StatusArgs    = @()
            Update-DynamicLabels
            Add-UiLogLine ([string]::Format($t.LogUpdErr, $errText)) $true

            Set-ControlsEnabled $true
            $btnUpdateBadge.IsEnabled = $true

            $msg = [string]::Format($t.UpdErrOpenMsg, $errText, $script:availableUpdate.Tag)
            $ans = [System.Windows.MessageBox]::Show($window, $msg, $t.UpdTitle, [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
            if ($ans -eq [System.Windows.MessageBoxResult]::Yes -and $script:availableUpdate.ReleaseUrl) {
                try { Start-Process $script:availableUpdate.ReleaseUrl } catch {}
            }
        }
    }
})

function Start-AutoUpdate([bool]$UpdateConfig = $false) {
    if ($script:isUpdatingNow -or $sync.IsRunning -or (-not $script:availableUpdate) -or (-not $script:availableUpdate.Available)) { return }
    $script:isUpdatingNow = $true
    $t = $L[$sync.Lang]

    Set-ControlsEnabled $false
    $btnUpdateBadge.IsEnabled = $false

    $prgMain.IsIndeterminate = $true
    $prgMain.Foreground      = $brushes.RunBd
    $sync.StatusKey          = 'StUpdDownloading'
    $sync.StatusArgs         = @($script:availableUpdate.Tag)
    Update-DynamicLabels
    Add-UiLogLine ([string]::Format($t.LogUpdStart, $script:availableUpdate.Tag)) $true

    $script:updDlPs = [powershell]::Create()
    $null = $script:updDlPs.AddScript($updateDownloadScript).AddArgument($repoOwner).AddArgument($repoName).AddArgument($script:availableUpdate.Tag).AddArgument($script:availableUpdate.VersionStr).AddArgument($appVersion).AddArgument($srcFullPath).AddArgument($UpdateConfig)
    $script:updDlHandle = $script:updDlPs.BeginInvoke()
    $updDlTimer.Start()
}

function Start-UpdateCheck([bool]$IsManual) {
    if ($script:updCheckHandle -or $script:isUpdatingNow) { return }
    $script:manualUpdateCheck = $IsManual
    if ($IsManual -and (-not $sync.IsRunning)) {
        $sync.StatusKey  = 'StUpdChecking'
        $sync.StatusArgs = @()
        Update-DynamicLabels
    }
    $script:updCheckPs = [powershell]::Create()
    $null = $script:updCheckPs.AddScript($updateCheckScript).AddArgument($repoOwner).AddArgument($repoName).AddArgument($appVersion)
    $script:updCheckHandle = $script:updCheckPs.BeginInvoke()
    $updCheckTimer.Start()
}

$btnUpdateBadge.Add_Click({
    if ($script:availableUpdate -and $script:availableUpdate.Available -and (-not $sync.IsRunning) -and (-not $script:isUpdatingNow)) {
        $uAns = Show-UpdatePrompt $script:availableUpdate
        if ($uAns -and $uAns.Confirmed) {
            Start-AutoUpdate ([bool]$uAns.UpdateConfig)
        }
    }
})

$btnVersion.Add_Click({
    if (-not $sync.IsRunning -and -not $script:isUpdatingNow) {
        Start-UpdateCheck $true
    }
})

$updCheckTimer = New-Object System.Windows.Threading.DispatcherTimer
$updCheckTimer.Interval = [TimeSpan]::FromMilliseconds(200)
$updCheckTimer.Add_Tick({
    if ($script:updCheckHandle -and $script:updCheckHandle.IsCompleted) {
        $updCheckTimer.Stop()
        $res = $null
        try {
            $res = $script:updCheckPs.EndInvoke($script:updCheckHandle) | Select-Object -First 1
        } catch {}
        finally {
            if ($script:updCheckPs) { $script:updCheckPs.Dispose(); $script:updCheckPs = $null }
            $script:updCheckHandle = $null
        }

        $wasManual = $script:manualUpdateCheck
        $script:manualUpdateCheck = $false

        if ($res -and $res.Available) {
            $script:availableUpdate    = $res
            $btnUpdateBadge.Content    = [string]::Format($L[$sync.Lang].UpdBadge, $res.Tag)
            $btnUpdateBadge.Visibility = 'Visible'

            if ((-not $sync.IsRunning) -and (-not $script:isUpdatingNow)) {
                $uAns = Show-UpdatePrompt $res
                if ($uAns -and $uAns.Confirmed) {
                    Start-AutoUpdate ([bool]$uAns.UpdateConfig)
                }
            }
        } elseif ($wasManual -and (-not $sync.IsRunning)) {
            if ($res -and $res.Checked) {
                $sync.StatusKey  = 'StUpdLatest'
                $sync.StatusArgs = @($appVersion)
            } else {
                $sync.StatusKey  = 'StUpdCheckErr'
                $sync.StatusArgs = @()
            }
            Update-DynamicLabels
        }
    }
})

$window.Add_ContentRendered({
    if ($cliAutoStart) {
        Start-BackgroundJob $cliAudit
    } elseif (-not $cliNoUpdate) {
        Start-UpdateCheck $false
    }
})

$window.Add_Closing({
    param($sender, $e)
    if ($sync.IsRunning) {
        $t = $L[$sync.Lang]
        $ans = [System.Windows.MessageBox]::Show($window, $t.ConfirmCloseBody, $t.ConfirmCloseTitle, [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
        if ($ans -ne [System.Windows.MessageBoxResult]::Yes) {
            $e.Cancel = $true
        }
    }
})

$window.Add_Closed({
    $pollTimer.Stop()
    $shutTimer.Stop()
    $copyTimer.Stop()
    $savePresetTimer.Stop()
    $cacheTimer.Stop()
    $updCheckTimer.Stop()
    $updDlTimer.Stop()
    $sync.CancelRequested = $true
    Set-StayAwake $false
    Stop-ActiveChildProcess
    if ($script:workerPs) {
        try { $script:workerPs.Stop(); $script:workerPs.Dispose() } catch {}
    }
    if ($script:cachePs) {
        try { $script:cachePs.Stop(); $script:cachePs.Dispose() } catch {}
    }
    if ($script:updCheckPs) {
        try { $script:updCheckPs.Stop(); $script:updCheckPs.Dispose() } catch {}
    }
    if ($script:updDlPs) {
        try { $script:updDlPs.Stop(); $script:updDlPs.Dispose() } catch {}
    }
    Invoke-SelfCleanup
})

Sync-CheckboxesFromState
Apply-Language $initialLang
$null = $window.ShowDialog()
