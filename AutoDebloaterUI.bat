@echo off
chcp 65001 >nul
set "SELF=%~f0"
set "RAW_ARGS=%*"
set "WORK_DIR=%ProgramData%\AutoDebloaterUI"

:: 1. Проверка прав администратора (с сохранением CLI-аргументов)
net session >nul 2>&1
if %errorLevel% neq 0 (
    powershell -NoProfile -WindowStyle Hidden -Command "$a = $env:RAW_ARGS; if ([string]::IsNullOrWhiteSpace($a)) { Start-Process -FilePath $env:SELF -Verb RunAs } else { Start-Process -FilePath $env:SELF -ArgumentList $a -Verb RunAs }"
    exit /b
)

:: 2. Самокопирование в %ProgramData%\AutoDebloaterUI (исходные файлы на флешке/ПК не трогаются)
if /i not "%~dp0"=="%WORK_DIR%\" (
    if not exist "%WORK_DIR%" mkdir "%WORK_DIR%" >nul 2>&1
    copy /y "%~f0" "%WORK_DIR%\run.bat" >nul

    if exist "%~dp0config.json" (
        copy /y "%~dp0config.json" "%WORK_DIR%\config.json" >nul
    ) else (
        if exist "%WORK_DIR%\config.json" del /f /q "%WORK_DIR%\config.json" >nul 2>&1
    )

    if exist "%~dp0winutil.ps1" (
        copy /y "%~dp0winutil.ps1" "%WORK_DIR%\winutil.ps1" >nul
    ) else (
        if exist "%WORK_DIR%\winutil.ps1" del /f /q "%WORK_DIR%\winutil.ps1" >nul 2>&1
    )

    if exist "%~dp0settings.json" (
        copy /y "%~dp0settings.json" "%WORK_DIR%\settings.json" >nul
    ) else (
        if exist "%WORK_DIR%\settings.json" del /f /q "%WORK_DIR%\settings.json" >nul 2>&1
    )

    set "SRC_DIR=%~dp0"
    powershell -NoProfile -WindowStyle Hidden -Command "[System.IO.File]::WriteAllText((Join-Path $env:WORK_DIR 'src_path.txt'), ('' + $env:SRC_DIR), [System.Text.UTF8Encoding]::new($false)); [System.IO.File]::WriteAllText((Join-Path $env:WORK_DIR 'src_file.txt'), ('' + $env:SELF), [System.Text.UTF8Encoding]::new($false)); [System.IO.File]::WriteAllText((Join-Path $env:WORK_DIR 'cli_args.txt'), ('' + $env:RAW_ARGS), [System.Text.UTF8Encoding]::new($false))"
    powershell -NoProfile -WindowStyle Hidden -Command "Start-Process -FilePath (Join-Path $env:WORK_DIR 'run.bat') -WindowStyle Hidden"
    exit /b
)

:: 3. Извлечение скрипта (UTF-8 с BOM для корректной кириллицы в PS 5.1)
set "TMP_PS1=%WORK_DIR%\AutoDebloaterUI_GUI.ps1"
powershell -NoProfile -WindowStyle Hidden -Command "$f = Get-Content -LiteralPath $env:SELF -Encoding UTF8; $start = ($f | Select-String -Pattern '^###PS_START###$' | Select-Object -First 1).LineNumber; if ($start) { [System.IO.File]::WriteAllLines($env:TMP_PS1, $f[$start..($f.Count-1)], [System.Text.UTF8Encoding]::new($true)) }"

if not exist "%TMP_PS1%" (
    powershell -NoProfile -Command "Add-Type -AssemblyName PresentationFramework; [System.Windows.MessageBox]::Show('Failed to extract AutoDebloaterUI script.', 'Error', 'OK', 'Error')"
    exit /b 1
)

:: 4. Запуск графического (или тихого) скрипта без чёрной консоли
powershell -NoProfile -WindowStyle Hidden -Command "Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-STA','-WindowStyle','Hidden','-File',$env:TMP_PS1) -WindowStyle Hidden"
exit /b

###PS_START###
$sysDrive       = if ($env:SystemDrive) { $env:SystemDrive } else { 'C:' }
$sysDriveLetter = $sysDrive.TrimEnd(':')
$sysRoot        = if ($env:SystemRoot) { $env:SystemRoot } else { "$sysDrive\Windows" }
$progData       = if ($env:ProgramData) { $env:ProgramData } else { "$sysDrive\ProgramData" }
Set-Location "$sysDrive\"

$appVersion       = '1.2'
$repoOwner        = 'HowToCode26'
$repoName         = 'AutoDebloaterUI'
$workDir          = Join-Path $progData 'AutoDebloaterUI'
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
$cliPreset     = $null
if ($cliTokens -contains 'full') { $cliPreset = 'full' }
elseif ($cliTokens -contains 'clean') { $cliPreset = 'clean' }
elseif (($cliTokens -contains 'safe') -or ($cliTokens -contains 'recommended')) { $cliPreset = 'safe' }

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
        BadgeUsb         = 'Запущено из ProgramData — флешку можно вынимать'
        BadgeLocal       = 'Автономный режим (ProgramData)'
        BadgeNet         = 'Сетевой запуск — автономная копия в ProgramData'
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
        ChkProvisioned   = 'Удалить рекламные Provisioned UWP-приложения (для новых профилей)'
        ChkHiber         = 'Отключить гибернацию и «Быстрый запуск» (powercfg /h off)'
        ChkProfiles      = 'Деблоат всех профилей (адаптивно под Win 10/11 + проверка записи + автозагрузка)'
        ChkVisuals       = 'Упростить визуальные эффекты и анимации интерфейса (8 твиков)'
        ChkBrowsers      = 'Очистить Temp и кэш браузеров (Chrome, Edge, Brave, Opera, Vivaldi, Yandex, Firefox)'
        ChkHistory       = 'Удалить историю посещений браузеров (пароли и закладки сохраняются)'
        ChkSysClean      = 'Очистить Корзину, кэш Windows Update (с ожиданием служб) и Delivery Optimization'
        ChkWinSxS        = 'Очистить хранилище компонентов WinSxS (DISM StartComponentCleanup)'
        ChkNetPrint      = 'Сбросить кэш DNS и очистить очередь спулера печати (Print Spooler)'
        ChkSfcDism       = 'Проверить и восстановить целостность Windows (DISM RestoreHealth + SFC)'
        ChkShutdown      = 'Автоматически выключить ПК через 20 секунд после завершения'
        TipRestore       = "Создаёт точку восстановления Windows (Checkpoint-Computer) на системном диске перед изменениями.`n`nЕсли точка уже создавалась за последние 24 часа, скрипт запишет предупреждение и продолжит работу."
        TipWinUtil       = "Проверяет доступ к christitus.com (с принудительным TLS 1.2) и запускает официальный Chris Titus WinUtil.`n`nЕсли интернета нет, скрипт проверит наличие локального файла winutil.ps1 рядом с собой и запустит его в офлайн-режиме."
        TipPolicies      = "Записывает машинные политики в HKLM\SOFTWARE\Policies и сразу проверяет их чтением [VERIFIED]:`n• запрещает автоустановку потребительских приложений и советы (CloudContent);`n• отключает Copilot (WindowsCopilot);`n• отключает виджеты на Windows 11 или «Новости и интересы» на Windows 10;`n• отключает фоновый режим и ускорение запуска Edge (StartupBoost/BackgroundMode);`n• отключает экран «Давайте завершим настройку устройства» после обновлений.`n`nПолитики действуют сразу для всех текущих и будущих пользователей и устойчивы к обновлениям Windows."
        TipProvisioned   = "Удаляет предустановленные рекламные UWP-пакеты из образа системы (Remove-AppxProvisionedPackage): Clipchamp, Bing News/Weather, Solitaire, GetStarted, Office Hub, People, Skype, To Do, Feedback Hub, Zune Video, потребительский Teams.`n`nПосле этого они больше не будут автоматически устанавливаться новым пользователям. Store, Xbox, Калькулятор и Фото не затрагиваются."
        TipHiber         = "Выполняет powercfg /h off — отключает гибернацию и «Быстрый запуск», удаляя hiberfil.sys (освобождает 3–12 ГБ).`n`nПо умолчанию снято, чтобы не отключать гибернацию на личных ноутбуках."
        TipProfiles      = "Проходит по всем профилям пользователей (включая шаблон Default, пропуская служебные defaultuser0/TEMP/.bak) с 3 попытками загрузки занятых кустов реестра и контрольной проверкой [VERIFIED]:`n• отключает фоновые приложения, рекламный ID, 9 флагов ContentDeliveryManager и экран OOBE;`n• на Windows 11: скрывает виджеты, кнопку Copilot и возвращает классическое меню ПКМ;`n• завершает активные OneDrive/Teams/Edge и удаляет их записи из автозагрузки профилей."
        TipVisuals       = "Отключает лишние анимации окон и панели задач, тени значков, Aero Peek, уменьшает задержку меню и отключает показ содержимого окна при перетаскивании (DragFullWindows = 0).`n`nПо умолчанию снято — удобно включать на офисных и слабых ПК."
        TipBrowsers      = "Закрывает поддерживаемые браузеры и очищает AppData\Local\Temp и кэши во всех профилях для Chrome, Edge, Brave, Opera / Opera GX, Vivaldi, Yandex Browser и Firefox.`n`nПароли, закладки, история, куки и расширения НЕ удаляются."
        TipHistory       = "Удаляет файлы истории посещений в Chromium-браузерах (Chrome, Edge, Brave, Opera, Vivaldi, Yandex) во всех профилях.`n`nПароли, закладки и куки сохраняются. История Firefox намеренно пропускается, чтобы не повредить закладки в places.sqlite."
        TipSysClean      = "Выполняет системную очистку на системном диске:`n• очищает Корзину всех пользователей;`n• останавливает wuauserv, bits и UsoSvc с реальным ожиданием статуса Stopped (до 15 сек), очищает SoftwareDistribution\Download и возвращает службы обратно;`n• очищает кэш Delivery Optimization."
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
        LogProvDone      = '  [OK] Удалено Provisioned-пакетов: {0}'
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
        UpdNote          = 'Будет обновлён только файл AutoDebloaterUI.bat. Ваши config.json и settings.json останутся без изменений.'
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
        TipAutoSaveLog   = "Автоматически сохраняет полный отчёт работы (Logs\AutoDebloaterUI_v1.2_<ПК>_<Дата>.txt) в папку запуска (например, на флешку) после каждого прогона или аудита."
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
    }
    EN = @{
        Title            = 'AutoDebloaterUI'
        SysInfoFmt       = '{0}  |  {1} (Build {2})  |  Free on {3} {4} GB'
        CfgAuto          = 'WinUtil: Auto (config.json)'
        CfgInter         = 'WinUtil: Interactive'
        CfgLocalTag      = ' + local winutil.ps1'
        BadgeUsb         = 'Running from ProgramData — safe to remove USB'
        BadgeLocal       = 'Standalone mode (ProgramData)'
        BadgeNet         = 'Network launch — running locally from ProgramData'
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
        ChkProvisioned   = 'Remove consumer Provisioned UWP bloatware (for future profiles)'
        ChkHiber         = 'Disable Hibernation and Fast Startup (powercfg /h off)'
        ChkProfiles      = 'Debloat all user profiles (Win 10/11 aware + read-back verify + startup)'
        ChkVisuals       = 'Simplify UI animations and visual effects (8 tweaks)'
        ChkBrowsers      = 'Clean Temp & browser cache (Chrome, Edge, Brave, Opera, Vivaldi, Yandex, Firefox)'
        ChkHistory       = 'Clear browsing history (keeps saved passwords and bookmarks)'
        ChkSysClean      = 'Empty Recycle Bin, Windows Update cache (service wait) & Delivery Optimization'
        ChkWinSxS        = 'Clean WinSxS component store (DISM StartComponentCleanup)'
        ChkNetPrint      = 'Flush DNS cache & clear stuck Print Spooler jobs'
        ChkSfcDism       = 'Verify & repair Windows integrity (DISM RestoreHealth + SFC)'
        ChkShutdown      = 'Automatically shut down PC 20 seconds after completion'
        TipRestore       = "Creates a Windows System Restore Point (Checkpoint-Computer) on the system drive before making changes.`n`nIf Windows enforces the 24-hour cooldown, a warning is logged and execution continues safely."
        TipWinUtil       = "Checks connectivity to christitus.com (with enforced TLS 1.2) and runs the official Chris Titus WinUtil script.`n`nIf offline, automatically falls back to a local winutil.ps1 placed next to the script."
        TipPolicies      = "Writes machine-wide policies under HKLM\SOFTWARE\Policies and verifies each with read-back [VERIFIED]:`n• blocks consumer app auto-installs and tips (CloudContent);`n• disables Copilot (WindowsCopilot);`n• disables Widgets on Windows 11 or News & Interests on Windows 10;`n• disables Edge Startup Boost & Background Mode so Edge won't re-add autostart;`n• blocks the post-update 'Let's finish setting up your device' OOBE screen.`n`nPolicies apply to all current and future users and survive Windows Updates."
        TipProvisioned   = "Removes pre-installed consumer UWP packages from the OS image (Remove-AppxProvisionedPackage): Clipchamp, Bing News/Weather, Solitaire, GetStarted, Office Hub, People, Skype, To Do, Feedback Hub, Zune Video, consumer Teams.`n`nPrevents reinstallation for new user profiles. Store, Xbox, Calculator, and Photos are untouched."
        TipHiber         = "Runs powercfg /h off to disable Hibernation and Fast Startup, deleting hiberfil.sys (typically frees 3–12 GB).`n`nUnchecked by default to preserve hibernation on personal laptops."
        TipProfiles      = "Processes all user profiles (including Default, skipping system/temp profiles like defaultuser0/TEMP/.bak) with 3 reg-load retries and read-back verification [VERIFIED]:`n• disables background apps, Advertising ID, 9 ContentDeliveryManager flags, and OOBE prompt;`n• on Windows 11: hides Widgets, Copilot button, and restores classic right-click menu;`n• stops running OneDrive/Teams/Edge processes and removes their startup entries."
        TipVisuals       = "Disables extra window/taskbar animations, icon shadows, Aero Peek, lowers menu delay, and disables showing window contents while dragging (DragFullWindows = 0).`n`nUnchecked by default — ideal for older or office PCs."
        TipBrowsers      = "Closes supported browsers and clears AppData\Local\Temp plus caches across all profiles for Chrome, Edge, Brave, Opera / Opera GX, Vivaldi, Yandex Browser, and Firefox.`n`nPasswords, bookmarks, history, cookies, and extensions are NOT deleted."
        TipHistory       = "Deletes browsing history files in Chromium-based browsers (Chrome, Edge, Brave, Opera, Vivaldi, Yandex) across all profiles.`n`nPasswords, bookmarks, and cookies remain intact. Firefox history is skipped to protect bookmarks in places.sqlite."
        TipSysClean      = "Performs system drive cleanup:`n• empties the Recycle Bin for all users;`n• stops wuauserv, bits, and UsoSvc while polling until Stopped (up to 15s), clears SoftwareDistribution\Download, and restarts services;`n• clears the Delivery Optimization cache."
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
        LogProvDone      = '  [OK] Provisioned packages removed: {0}'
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
        UpdNote          = 'Only AutoDebloaterUI.bat will be replaced. Your config.json and settings.json will remain untouched.'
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
        TipAutoSaveLog   = "Automatically saves the full log (Logs\AutoDebloaterUI_v1.2_<PC>_<Date>.txt) to the launch folder (e.g. USB drive) after every run or audit."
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
    LogAll             = [System.Collections.Generic.List[string]]::new()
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
    OptHiber           = $false
    OptProfiles        = $true
    OptVisuals         = $false
    OptBrowsers        = $true
    OptHistory         = $false
    OptSysClean        = $true
    OptWinSxS          = $false
    OptNetPrint        = $false
    OptSfcDism         = $false
    OptRestartExplorer = $false
    OptAutoSaveLog     = $true
    PostAction         = 'none'
    OptShutdown        = $false
    LogFilter          = 'all'
    ActiveProc         = $null
})

# Применяем сохранённые настройки из settings.json (полная обратная совместимость с v1.1!)
if ($savedSettings) {
    $optNames = @('OptRestore','OptWinUtil','OptPolicies','OptProvisioned','OptHiber','OptProfiles','OptVisuals','OptBrowsers','OptHistory','OptSysClean','OptWinSxS','OptNetPrint','OptSfcDism','OptRestartExplorer','OptAutoSaveLog')
    foreach ($n in $optNames) {
        if ($null -ne $savedSettings.$n) { $sync[$n] = [bool]$savedSettings.$n }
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
            $sync.OptHistory = $false; $sync.OptSysClean = $true; $sync.OptWinSxS   = $false; $sync.OptNetPrint    = $false
            $sync.OptSfcDism = $false; $sync.OptRestartExplorer = $false
            $sync.PostAction = 'none'; $sync.OptShutdown = $false
        }
        'full' {
            $sync.OptRestore = $true;  $sync.OptWinUtil = $true;  $sync.OptPolicies = $true;  $sync.OptProvisioned = $true
            $sync.OptHiber   = $true;  $sync.OptProfiles = $true; $sync.OptVisuals  = $true;  $sync.OptBrowsers    = $true
            $sync.OptHistory = $true;  $sync.OptSysClean = $true; $sync.OptWinSxS   = $false; $sync.OptNetPrint    = $true
            $sync.OptSfcDism = $false; $sync.OptRestartExplorer = $false
            $sync.PostAction = 'shutdown'; $sync.OptShutdown = $true
        }
        'clean' {
            $sync.OptRestore = $false; $sync.OptWinUtil = $false; $sync.OptPolicies = $false; $sync.OptProvisioned = $false
            $sync.OptHiber   = $false; $sync.OptProfiles = $false;$sync.OptVisuals  = $false; $sync.OptBrowsers    = $true
            $sync.OptHistory = $false; $sync.OptSysClean = $true; $sync.OptWinSxS   = $false; $sync.OptNetPrint    = $true
            $sync.OptSfcDism = $false; $sync.OptRestartExplorer = $false
            $sync.PostAction = 'none'; $sync.OptShutdown = $false
        }
    }
}

# CLI-переопределения поверх дефолтов / settings.json
if ($cliPreset)     { Set-SyncPreset $cliPreset }
if ($cliWinSxS)     { $sync.OptWinSxS   = $true }
if ($cliRepair)     { $sync.OptSfcDism  = $true }
if ($cliReboot)     { $sync.PostAction  = 'reboot';   $sync.OptShutdown = $false }
if ($cliShutdown)   { $sync.PostAction  = 'shutdown'; $sync.OptShutdown = $true }
if ($cliNoShutdown) { $sync.PostAction  = 'none';     $sync.OptShutdown = $false }

$script:cleanupTriggered = $false
$script:skipSelfCleanup  = $false
function Invoke-SelfCleanup {
    if ($script:cleanupTriggered -or $script:skipSelfCleanup) { return }
    $script:cleanupTriggered = $true
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'cmd.exe'
    $psi.Arguments = "/c timeout /t 2 /nobreak >nul & rmdir /s /q `"$workDir`""
    $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
    $psi.CreateNoWindow = $true
    [System.Diagnostics.Process]::Start($psi) | Out-Null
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
        $sync.LogQueue.Enqueue([pscustomobject]@{ Text = $line; Verbose = $IsVerbose; Summary = $isSummary })
        $sync.LogAll.Add($line)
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

    function Convert-RegToPsPath([string]$RegPath) {
        if ($RegPath -like 'HKLM\*') { return 'Registry::HKEY_LOCAL_MACHINE\' + $RegPath.Substring(5) }
        if ($RegPath -like 'HKU\*')  { return 'Registry::HKEY_USERS\' + $RegPath.Substring(4) }
        if ($RegPath -like 'HKCU\*') { return 'Registry::HKEY_CURRENT_USER\' + $RegPath.Substring(5) }
        return $RegPath
    }

    function Set-RegVal {
        param([string]$RegPath, [string]$Name, [string]$Value, [string]$Type = 'REG_DWORD')
        reg add "$RegPath" /v "$Name" /t "$Type" /d "$Value" /f >$null 2>&1
        return ($LASTEXITCODE -eq 0)
    }

    function Test-RegVal {
        param([string]$RegPath, [string]$Name, [string]$Expected)
        try {
            $psPath = Convert-RegToPsPath $RegPath
            if (-not (Test-Path -LiteralPath $psPath)) { return $false }
            $item = Get-ItemProperty -LiteralPath $psPath -Name $Name -ErrorAction Stop
            return ("$($item.$Name)" -eq "$Expected")
        } catch {
            return $false
        }
    }

    function Test-Win11ClassicMenu([string]$RegRoot) {
        try {
            $psPath = Convert-RegToPsPath "$RegRoot\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32"
            if (-not (Test-Path -LiteralPath $psPath)) { return $false }
            $val = (Get-Item -LiteralPath $psPath -ErrorAction Stop).GetValue('')
            return ($null -ne $val -and "$val" -eq '')
        } catch {
            return $false
        }
    }

    function Test-WebAvailable([string]$Url) {
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            $req = [System.Net.WebRequest]::Create($Url)
            $req.Timeout = 5000
            $req.Method  = 'GET'
            $resp = $req.GetResponse()
            $resp.Close()
            return $true
        } catch {
            return $false
        }
    }

    function Stop-ServiceReliable([string]$SvcName, [int]$MaxSeconds = 15) {
        $svc = Get-Service -Name $SvcName -ErrorAction SilentlyContinue
        if (-not $svc) { return @{ Exists = $false; WasRunning = $false; Status = 'NotFound' } }
        $wasRunning = ($svc.Status -eq 'Running' -or $svc.Status -eq 'StartPending')
        if ($svc.Status -ne 'Stopped') {
            try { Stop-Service -Name $SvcName -Force -ErrorAction SilentlyContinue } catch {}
            sc.exe stop $SvcName >$null 2>&1
            $waited = 0
            while ($waited -lt $MaxSeconds) {
                Start-Sleep -Milliseconds 500
                $waited += 0.5
                $svc.Refresh()
                if ($svc.Status -eq 'Stopped') { break }
            }
        }
        $svc.Refresh()
        return @{ Exists = $true; WasRunning = $wasRunning; Status = "$($svc.Status)" }
    }

    function Get-TargetUserProfiles {
        $plReg = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList' -ErrorAction SilentlyContinue
        $profDir = if ($plReg -and $plReg.ProfilesDirectory) { [Environment]::ExpandEnvironmentVariables($plReg.ProfilesDirectory) } else { "$($sync.SysDrive)\Users" }
        $defDir  = if ($plReg -and $plReg.Default) { [Environment]::ExpandEnvironmentVariables($plReg.Default) } else { Join-Path $profDir 'Default' }

        $excluded = @('public', 'all users', 'default user', 'defaultuser0')
        $seen     = @{}
        $result   = [System.Collections.Generic.List[object]]::new()

        $addPath = {
            param([string]$FullPath)
            if (-not $FullPath) { return }
            $cleanPath = $FullPath.TrimEnd('\')
            if (-not (Test-Path -LiteralPath $cleanPath -PathType Container)) { return }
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

        # Профили из WMI (корректно подхватывает перенесённые профили на других дисках)
        $cimAll = Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue
        foreach ($cp in $cimAll) {
            if ($cp.Special) { continue }
            if ($cp.LocalPath) { & $addPath $cp.LocalPath }
        }
        # Профили из ProfilesDirectory + шаблон Default
        if (Test-Path -LiteralPath $profDir) {
            Get-ChildItem -LiteralPath $profDir -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object {
                & $addPath $_.FullName
            }
        }
        & $addPath $defDir

        return @{ Profiles = $result.ToArray(); Cim = $cimAll }
    }

    function Mount-ProfileHive {
        param($Profile, $CimProfiles)
        $ntuser = Join-Path $Profile.FullName 'NTUSER.DAT'
        if (-not (Test-Path -LiteralPath $ntuser)) { return $null }

        $matchedCim = $CimProfiles | Where-Object { $_.LocalPath -and ($_.LocalPath.TrimEnd('\') -ieq $Profile.FullName.TrimEnd('\')) } | Select-Object -First 1
        if ($matchedCim -and $matchedCim.SID -and (Test-Path -LiteralPath "Registry::HKEY_USERS\$($matchedCim.SID)")) {
            return @{ Root = "HKU\$($matchedCim.SID)"; Loaded = $false; HiveName = $null }
        }

        $safeName = $Profile.Name -replace '[^a-zA-Z0-9]', '_'
        $hiveName = "AutoDebloatHive_$safeName"
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            reg load "HKU\$hiveName" "$ntuser" >$null 2>&1
            if ($LASTEXITCODE -eq 0) {
                return @{ Root = "HKU\$hiveName"; Loaded = $true; HiveName = $hiveName }
            }
            if ($attempt -lt 3) { Start-Sleep -Seconds 1 }
        }
        return $null
    }

    function Dismount-ProfileHive($HiveInfo) {
        if ($HiveInfo -and $HiveInfo.Loaded -and $HiveInfo.HiveName) {
            [gc]::Collect()
            [gc]::WaitForPendingFinalizers()
            Start-Sleep -Milliseconds 300
            reg unload "HKU\$($HiveInfo.HiveName)" >$null 2>&1
        }
    }

    function Invoke-ExternalLogged([string]$ExePath, [string]$Arguments) {
        if ($sync.CancelRequested) { return -1 }
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName               = $ExePath
        $psi.Arguments              = $Arguments
        $psi.UseShellExecute        = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError  = $false
        $psi.CreateNoWindow         = $true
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
                        $isImportantExt = ($clean -match '\[ERROR\]|\[WARN\]|===|Finished with|Tweaks\s+\d+\s+item')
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
        @{ Path = 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\UserProfileEngagement'; Name = 'ScoobeSystemSettingEnabled'; Val = '0'; Type = 'REG_DWORD'; Label = 'UserProfileEngagement\ScoobeSystemSettingEnabled' }
    )
    if ($sync.IsWin11) {
        $hklmPolicies += @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Dsh'; Name = 'AllowNewsAndInterests'; Val = '0'; Type = 'REG_DWORD'; Label = 'Dsh\AllowNewsAndInterests (Win11 Widgets)' }
    } else {
        $hklmPolicies += @{ Path = 'HKLM\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds'; Name = 'EnableFeeds'; Val = '0'; Type = 'REG_DWORD'; Label = 'Windows Feeds\EnableFeeds (Win10 Feeds)' }
    }

    $bloatPatterns = @(
        'Clipchamp.Clipchamp',
        'Microsoft.BingNews',
        'Microsoft.BingWeather',
        'Microsoft.Getstarted',
        'Microsoft.MicrosoftOfficeHub',
        'Microsoft.MicrosoftSolitaireCollection',
        'Microsoft.People',
        'Microsoft.SkypeApp',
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

            # 4. Проверка профилей (без записи!)
            $profData = Get-TargetUserProfiles
            $profiles = $profData.Profiles
            $sync.ProfilesTotal = $profiles.Count
            $sync.ProfilesDone  = 0
            Write-Log ([string]::Format((Get-Tr 'LogAuditProfHead'), $profiles.Count))

            $idx = 0
            foreach ($profile in $profiles) {
                if (Test-Cancelled) { return }
                $idx++
                $hive = Mount-ProfileHive -Profile $profile -CimProfiles $profData.Cim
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
                        $runEntries = reg query "$($hive.Root)\Software\Microsoft\Windows\CurrentVersion\Run" 2>$null
                        if ($runEntries) {
                            foreach ($line in $runEntries) {
                                if ($line -match '^\s+(.+?)\s+REG_') {
                                    $vName = $matches[1].Trim()
                                    if ($vName -match 'OneDrive|Teams|MicrosoftEdgeAutoLaunch') { $runBadNames.Add($vName) }
                                }
                            }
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
            $wuPath = Join-Path $sync.SysRoot 'SoftwareDistribution\Download'
            $wuMB   = 0
            if (Test-Path -LiteralPath $wuPath) {
                $wuBytes = (Get-ChildItem -LiteralPath $wuPath -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
                if ($wuBytes) { $wuMB = [math]::Round(($wuBytes / 1MB), 1) }
            }
            $spoolPath = Join-Path $sync.SysRoot 'System32\spool\PRINTERS'
            $spoolCnt  = 0
            if (Test-Path -LiteralPath $spoolPath) {
                $spoolCnt = @(Get-ChildItem -LiteralPath $spoolPath -File -Force -ErrorAction SilentlyContinue).Count
            }
            Write-Log ([string]::Format((Get-Tr 'LogAuditDisk'), $wuMB, $spoolCnt))
            Write-Log (Get-Tr 'LogAuditEnd')

            $sync.Progress      = 100
            $sync.StatusKey     = 'StAuditDone'
            $sync.StatusArgs    = @()
            $sync.AuditFinished = $true
            return
        }

        # ================= ОСНОВНОЙ РАБОЧИЙ ЦИКЛ =================
        $freeBefore = (Get-PSDrive -Name $sync.SysDriveLetter -ErrorAction SilentlyContinue).Free

        # --- ЭТАП 1: Точка восстановления + WinUtil + Политики HKLM + Provisioned UWP + Гибернация ---
        if ($sync.OptRestore -or $sync.OptWinUtil -or $sync.OptPolicies -or $sync.OptProvisioned -or $sync.OptHiber) {
            $sync.Step1    = 'run'
            $sync.Progress = 3

            if ($sync.OptRestore) {
                $sync.StatusKey  = 'StRestore'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogRestoreStart')
                try {
                    Enable-ComputerRestore -Drive "$($sync.SysDrive)\" -ErrorAction SilentlyContinue
                    Checkpoint-Computer -Description "AutoDebloaterUI v$($sync.AppVersion)" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
                    Write-Log (Get-Tr 'LogRestoreOk')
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

                $onlineOk = Test-WebAvailable 'https://christitus.com/win'
                if ($onlineOk) {
                    if ($sync.HasConfig) {
                        Write-Log (Get-Tr 'LogWinAuto')
                        $cmdArg = "-NoProfile -ExecutionPolicy Bypass -Command `"[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; & { & ([scriptblock]::Create((irm 'https://christitus.com/win'))) -Config '$($sync.CfgPath)' -Run } *>&1`""
                        $null = Invoke-ExternalLogged 'powershell.exe' $cmdArg
                    } else {
                        Write-Log (Get-Tr 'LogWinInter')
                        $proc = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; irm 'https://christitus.com/win' | iex`"" -PassThru
                        $sync.ActiveProc = $proc
                        $proc.WaitForExit()
                        $sync.ActiveProc = $null
                    }
                } elseif ($sync.HasLocalWinUtil) {
                    Write-Log (Get-Tr 'LogWinOffline')
                    if ($sync.HasConfig) {
                        $cmdArg = "-NoProfile -ExecutionPolicy Bypass -Command `"& '$($sync.LocalWinUtilPath)' -Config '$($sync.CfgPath)' -Run *>&1`""
                        $null = Invoke-ExternalLogged 'powershell.exe' $cmdArg
                    } else {
                        $proc = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$($sync.LocalWinUtilPath)`"" -PassThru
                        $sync.ActiveProc = $proc
                        $proc.WaitForExit()
                        $sync.ActiveProc = $null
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
                try {
                    $pkgs = @(Get-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Where-Object { $bloatPatterns -contains $_.DisplayName })
                    foreach ($pkg in $pkgs) {
                        try {
                            Remove-AppxProvisionedPackage -Online -PackageName $pkg.PackageName -ErrorAction Stop | Out-Null
                            $provRemoved++
                            Write-Log ([string]::Format((Get-Tr 'LogProvRem'), $pkg.DisplayName))
                        } catch {}
                    }
                } catch {}
                Write-Log ([string]::Format((Get-Tr 'LogProvDone'), $provRemoved))
                $sync.Progress = 23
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
        if ($sync.OptProfiles -or $sync.OptVisuals -or $sync.OptBrowsers -or $sync.OptHistory) {
            $sync.Step2      = 'run'
            $sync.StatusKey  = 'StStep2Scan'
            $sync.StatusArgs = @()

            if ($sync.OptBrowsers -or $sync.OptHistory) {
                Write-Log (Get-Tr 'LogCloseBr')
                Stop-Process -Name chrome, msedge, brave, opera, vivaldi, browser, firefox -Force -ErrorAction SilentlyContinue
            }
            if ($sync.OptProfiles) {
                Write-Log (Get-Tr 'LogStopApps')
                Stop-Process -Name OneDrive, Teams, ms-teams, msedge -Force -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 500
            }

            $profData       = Get-TargetUserProfiles
            $profiles       = $profData.Profiles
            $cacheSubDirs   = @('Cache', 'Code Cache', 'GPUCache', 'Service Worker\CacheStorage', 'Service Worker\ScriptCache')
            $historyFiles   = @('History', 'History-journal', 'Visited Links', 'Top Sites', 'Top Sites-journal', 'Media History', 'Media History-journal')
            $ffCacheSubDirs = @('cache2', 'startupCache', 'jumpListCache', 'thumbnails')

            $sync.ProfilesTotal = $profiles.Count
            $sync.ProfilesDone  = 0
            Write-Log ([string]::Format((Get-Tr 'LogProfCount'), $profiles.Count))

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
                            cmd /c "del /f /s /q `"$userTemp\*`" >nul 2>&1 & for /d %x in (`"$userTemp\*`") do @rd /s /q `"%x`" >nul 2>&1"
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
                                if (Test-Path -LiteralPath $rcPath) { cmd /c "rd /s /q `"$rcPath`"" >$null 2>&1 }
                            }
                        }
                        $bProfiles = Get-ChildItem -LiteralPath $bRoot -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' }
                        foreach ($bp in $bProfiles) {
                            if ($sync.OptBrowsers) {
                                foreach ($sub in $cacheSubDirs) {
                                    $target = Join-Path $bp.FullName $sub
                                    if (Test-Path -LiteralPath $target) { cmd /c "rd /s /q `"$target`"" >$null 2>&1 }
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
                                    if (Test-Path -LiteralPath $target) { cmd /c "rd /s /q `"$target`"" >$null 2>&1 }
                                }
                            }
                        }

                        $ffRoot = Join-Path $profile.FullName 'AppData\Local\Mozilla\Firefox\Profiles'
                        if (Test-Path -LiteralPath $ffRoot) {
                            $ffProfiles = Get-ChildItem -LiteralPath $ffRoot -Directory -Force -ErrorAction SilentlyContinue
                            foreach ($ffp in $ffProfiles) {
                                foreach ($sub in $ffCacheSubDirs) {
                                    $target = Join-Path $ffp.FullName $sub
                                    if (Test-Path -LiteralPath $target) { cmd /c "rd /s /q `"$target`"" >$null 2>&1 }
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

                # 2b. Твики реестра профиля + контрольная проверка чтения
                if ($sync.OptProfiles -or $sync.OptVisuals) {
                    $hive = Mount-ProfileHive -Profile $profile -CimProfiles $profData.Cim
                    if (-not $hive) {
                        Write-Log ([string]::Format((Get-Tr 'LogProfSkip'), $profile.Name))
                    } else {
                        try {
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
                                    reg add "$($hive.Root)\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" /ve /t REG_SZ /f >$null 2>&1
                                    if ($LASTEXITCODE -eq 0) { $okCount++ }
                                    if (Test-Win11ClassicMenu $hive.Root) { $verifiedCount++ } else { $failedNames.Add('Win11ClassicMenu') }
                                }

                                $runKey     = "$($hive.Root)\Software\Microsoft\Windows\CurrentVersion\Run"
                                $runEntries = reg query "$runKey" 2>$null
                                if ($runEntries) {
                                    foreach ($line in $runEntries) {
                                        if ($line -match '^\s+(.+?)\s+REG_') {
                                            $valName = $matches[1].Trim()
                                            if ($valName -match 'OneDrive|Teams|MicrosoftEdgeAutoLaunch') {
                                                reg delete "$runKey" /v "$valName" /f >$null 2>&1
                                                if ($LASTEXITCODE -eq 0) { $runCleaned++ }
                                            }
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

                            if ($verifiedCount -eq $expectedCount) {
                                Write-Log ([string]::Format((Get-Tr 'LogProfOk'), $profile.Name, $okCount, $expectedCount, $verifiedCount, $runCleaned))
                            } else {
                                $failStr = $failedNames -join ', '
                                Write-Log ([string]::Format((Get-Tr 'LogProfWarn'), $profile.Name, $okCount, $expectedCount, $verifiedCount, $runCleaned, $failStr))
                            }
                        } finally {
                            Dismount-ProfileHive $hive
                        }
                    }
                }

                $sync.ProfilesDone = $idx
                $sync.Progress = 25 + [int](45 * ($idx / [math]::Max(1, $profiles.Count)))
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
        if ($sync.OptSysClean -or $sync.OptWinSxS -or $sync.OptNetPrint -or $sync.OptSfcDism -or $needExpRestart) {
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
                        cmd /c "del /f /s /q `"$wuDir\*`" >nul 2>&1 & for /d %x in (`"$wuDir\*`") do @rd /s /q `"%x`" >nul 2>&1"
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
                $sync.Progress = 84
            }

            if ($sync.OptWinSxS) {
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                $sync.StatusKey  = 'StWinSxS'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogWinSxS')
                $dismCode = Invoke-ExternalLogged 'dism.exe' '/Online /Cleanup-Image /StartComponentCleanup'
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                Write-Log ([string]::Format((Get-Tr 'LogWinSxSDone'), $dismCode))
                $sync.Progress = 91
            }

            if ($sync.OptSfcDism) {
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                $sync.StatusKey  = 'StSfcDism'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogSfcStart')
                $hCode = Invoke-ExternalLogged 'dism.exe' '/Online /Cleanup-Image /RestoreHealth'
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                Write-Log ([string]::Format((Get-Tr 'LogDismHealthOk'), $hCode))
                $sync.Progress = 95
                $sCode = Invoke-ExternalLogged 'sfc.exe' '/scannow'
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                Write-Log ([string]::Format((Get-Tr 'LogSfcOk'), $sCode))
            }

            if ($needExpRestart) {
                if (Test-Cancelled) { $sync.Step3 = 'cancel'; return }
                $sync.StatusKey  = 'StRestartExp'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogRestartExp')
                Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
                Start-Sleep -Milliseconds 800
                if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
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
    param($Owner, $Repo, $Tag, $ExpectedVerStr, $CurrentVer, $TargetBatPath)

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

        $rawText = $null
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

            # 2. Резервный вариант: извлечение AutoDebloaterUI.bat из ZIP-архива релиза
            if (-not $rawText) {
                try {
                    Add-Type -AssemblyName System.IO.Compression -ErrorAction SilentlyContinue
                    $zipUrl   = "https://github.com/$Owner/$Repo/releases/download/$Tag/AutoDebloaterUI-$Tag.zip"
                    $zipBytes = $wc.DownloadData($zipUrl)
                    if ($zipBytes -and $zipBytes.Length -gt 5000) {
                        $ms  = [System.IO.MemoryStream]::new($zipBytes)
                        $arc = [System.IO.Compression.ZipArchive]::new($ms, [System.IO.Compression.ZipArchiveMode]::Read)
                        try {
                            $entry = $arc.Entries | Where-Object { $_.Name -ieq 'AutoDebloaterUI.bat' } | Select-Object -First 1
                            if ($entry) {
                                $sr  = [System.IO.StreamReader]::new($entry.Open(), [System.Text.Encoding]::UTF8)
                                $txt = $sr.ReadToEnd().TrimStart([char]0xFEFF)
                                $sr.Close()
                                if ($txt.StartsWith('@echo off') -and $txt.Contains('###PS_START###') -and $txt.Length -gt 20000) {
                                    $rawText = $txt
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

        return @{ Success = $true; Path = $TargetBatPath; Error = '' }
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
            $tsUpd = (Get-Date).ToString('HH:mm:ss')
            $sync.LogAll.Add("[$tsUpd] $([string]::Format($L[$sync.Lang].LogUpdAvail, $updInfo.Tag, $appVersion))")
        }
    }

    # Автосохранение лога в <srcPath>\Logs или в %SystemDrive%\AutoDebloaterUI_Logs
    $logFileName = "AutoDebloaterUI_v${appVersion}_${pcName}_$((Get-Date).ToString('yyyyMMdd_HHmmss')).txt"
    $savedLog    = $false
    if ($srcPath -and (Test-Path -LiteralPath $srcPath)) {
        try {
            $logsDir = Join-Path $srcPath 'Logs'
            if (-not (Test-Path -LiteralPath $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }
            [System.IO.File]::WriteAllLines((Join-Path $logsDir $logFileName), $sync.LogAll, [System.Text.UTF8Encoding]::new($true))
            $savedLog = $true
        } catch {}
    }
    if (-not $savedLog) {
        try {
            $fbDir = "$sysDrive\AutoDebloaterUI_Logs"
            if (-not (Test-Path -LiteralPath $fbDir)) { New-Item -ItemType Directory -Path $fbDir -Force | Out-Null }
            [System.IO.File]::WriteAllLines((Join-Path $fbDir $logFileName), $sync.LogAll, [System.Text.UTF8Encoding]::new($true))
        } catch {}
    }

    if ((-not $cliAudit) -and (-not $cliNoShutdown)) {
        if ($sync.PostAction -eq 'shutdown') {
            shutdown /s /t 20 /c "AutoDebloaterUI silent run finished. Shutting down in 20 seconds..."
        } elseif ($sync.PostAction -eq 'reboot') {
            shutdown /r /t 20 /c "AutoDebloaterUI silent run finished. Rebooting in 20 seconds..."
        }
    }
    Invoke-SelfCleanup
    exit 0
}

# ================= ГРАФИЧЕСКИЙ РЕЖИМ (WPF) =================
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AutoDebloaterUI"
        Width="900" Height="790" MinWidth="780" MinHeight="660"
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
                        <TextBlock Text="{Binding}" TextWrapping="Wrap" MaxWidth="440" LineHeight="18"/>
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
            <Setter Property="ToolTipService.ShowDuration" Value="25000"/>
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
                <ScrollViewer MaxHeight="240" VerticalScrollBarVisibility="Auto" Padding="0,0,4,0">
                    <StackPanel>
                        <CheckBox x:Name="ChkRestore"     Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkWinUtil"     Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkPolicies"    Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkProvisioned" Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkHiber"       Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkProfiles"    Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkVisuals"     Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkBrowsers"    Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkHistory"     Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkSysClean"    Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkWinSxS"      Style="{StaticResource ModernCheckBox}"/>
                        <CheckBox x:Name="ChkNetPrint"    Style="{StaticResource ModernCheckBox}"/>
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
                        <CheckBox x:Name="ChkAutoSaveLog" Grid.Column="2" Style="{StaticResource CompactCheckBox}" VerticalAlignment="Center"/>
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

        <!-- Живой лог с фильтром вывода -->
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
                </Grid>
                <TextBox x:Name="TxtLog" Grid.Row="1" Background="Transparent" BorderThickness="0"
                         Foreground="#CBD5E1" FontFamily="Consolas" FontSize="11.5"
                         IsReadOnly="True" TextWrapping="Wrap"
                         VerticalScrollBarVisibility="Auto" AcceptsReturn="True"/>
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
                <Button x:Name="BtnVersion" Style="{StaticResource LangButton}" Content="v1.2" Padding="5,1" FontSize="11" Foreground="#6B7280" VerticalAlignment="Center"/>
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
$chkHiber         = $window.FindName('ChkHiber')
$chkProfiles      = $window.FindName('ChkProfiles')
$chkVisuals       = $window.FindName('ChkVisuals')
$chkBrowsers      = $window.FindName('ChkBrowsers')
$chkHistory       = $window.FindName('ChkHistory')
$chkSysClean      = $window.FindName('ChkSysClean')
$chkWinSxS        = $window.FindName('ChkWinSxS')
$chkNetPrint      = $window.FindName('ChkNetPrint')
$chkSfcDism       = $window.FindName('ChkSfcDism')
$chkRestartExp    = $window.FindName('ChkRestartExp')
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
    $chkRestore, $chkWinUtil, $chkPolicies, $chkProvisioned, $chkHiber,
    $chkProfiles, $chkVisuals, $chkBrowsers, $chkHistory,
    $chkSysClean, $chkWinSxS, $chkNetPrint, $chkSfcDism, $chkRestartExp, $chkAutoSaveLog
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
}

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

function Render-LogFromFilter {
    $sb = [System.Text.StringBuilder]::new()
    foreach ($e in $script:uiLogEntries) {
        if (Test-LogEntryVisible $e) {
            [void]$sb.AppendLine($e.Text)
        }
    }
    $txtLog.Text = $sb.ToString()
    $txtLog.ScrollToEnd()
}

function Add-UiLogLine([string]$msg, [bool]$IsSummary = $true) {
    $ts   = (Get-Date).ToString('HH:mm:ss')
    $line = "[$ts] $msg"
    $sync.LogAll.Add($line)
    $entry = [pscustomobject]@{ Text = $line; Verbose = $false; Summary = $IsSummary }
    $script:uiLogEntries.Add($entry)
    if (Test-LogEntryVisible $entry) {
        $txtLog.AppendText("$line`r`n")
        $txtLog.ScrollToEnd()
    }
}

function Sync-CheckboxesFromState {
    $chkRestore.IsChecked     = [bool]$sync.OptRestore
    $chkWinUtil.IsChecked     = [bool]$sync.OptWinUtil
    $chkPolicies.IsChecked    = [bool]$sync.OptPolicies
    $chkProvisioned.IsChecked = [bool]$sync.OptProvisioned
    $chkHiber.IsChecked       = [bool]$sync.OptHiber
    $chkProfiles.IsChecked    = [bool]$sync.OptProfiles
    $chkVisuals.IsChecked     = [bool]$sync.OptVisuals
    $chkBrowsers.IsChecked    = [bool]$sync.OptBrowsers
    $chkHistory.IsChecked     = [bool]$sync.OptHistory
    $chkSysClean.IsChecked    = [bool]$sync.OptSysClean
    $chkWinSxS.IsChecked      = [bool]$sync.OptWinSxS
    $chkNetPrint.IsChecked    = [bool]$sync.OptNetPrint
    $chkSfcDism.IsChecked     = [bool]$sync.OptSfcDism
    $chkRestartExp.IsChecked  = [bool]$sync.OptRestartExplorer
    $chkAutoSaveLog.IsChecked = [bool]$sync.OptAutoSaveLog
    Update-PostActionVisual
    Update-LogFilterVisual
}

function Read-CheckboxesToState {
    $sync.OptRestore         = [bool]$chkRestore.IsChecked
    $sync.OptWinUtil         = [bool]$chkWinUtil.IsChecked
    $sync.OptPolicies        = [bool]$chkPolicies.IsChecked
    $sync.OptProvisioned     = [bool]$chkProvisioned.IsChecked
    $sync.OptHiber           = [bool]$chkHiber.IsChecked
    $sync.OptProfiles        = [bool]$chkProfiles.IsChecked
    $sync.OptVisuals         = [bool]$chkVisuals.IsChecked
    $sync.OptBrowsers        = [bool]$chkBrowsers.IsChecked
    $sync.OptHistory         = [bool]$chkHistory.IsChecked
    $sync.OptSysClean        = [bool]$chkSysClean.IsChecked
    $sync.OptWinSxS          = [bool]$chkWinSxS.IsChecked
    $sync.OptNetPrint        = [bool]$chkNetPrint.IsChecked
    $sync.OptSfcDism         = [bool]$chkSfcDism.IsChecked
    $sync.OptRestartExplorer = [bool]$chkRestartExp.IsChecked
    $sync.OptAutoSaveLog     = [bool]$chkAutoSaveLog.IsChecked
    $sync.OptShutdown        = ($sync.PostAction -eq 'shutdown')
}

function Set-ControlsEnabled([bool]$Enabled) {
    foreach ($c in $allCheckboxes)  { $c.IsEnabled = $Enabled }
    foreach ($p in $allPresets)     { $p.IsEnabled = $Enabled }
    foreach ($b in $allPostButtons) { $b.IsEnabled = $Enabled }
    $btnStart.IsEnabled        = $Enabled
    $btnAudit.IsEnabled        = $Enabled
    $btnCacheWinUtil.IsEnabled = $Enabled -and (-not $script:isCachingWinUtil)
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
    if (-not [bool]$chkAutoSaveLog.IsChecked) { return }
    if ($sync.LogAll.Count -eq 0) { return }
    $t = $L[$sync.Lang]
    if ($srcPath -and (Test-Path -LiteralPath $srcPath)) {
        try {
            $logsDir  = Join-Path $srcPath 'Logs'
            if (-not (Test-Path -LiteralPath $logsDir)) { New-Item -ItemType Directory -Path $logsDir -Force | Out-Null }
            $fileName = "AutoDebloaterUI_v${appVersion}_${pcName}_$((Get-Date).ToString('yyyyMMdd_HHmmss')).txt"
            $fullOut  = Join-Path $logsDir $fileName
            [System.IO.File]::WriteAllLines($fullOut, $sync.LogAll, [System.Text.UTF8Encoding]::new($true))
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

function Update-DynamicLabels {
    $t = $L[$sync.Lang]

    $tpl = $t[$sync.StatusKey]
    if ($tpl) {
        if ($sync.StatusArgs -and $sync.StatusArgs.Count -gt 0) {
            $txtStatus.Text = [string]::Format($tpl, $sync.StatusArgs)
        } else {
            $txtStatus.Text = $tpl
        }
    }

    if ($script:uiStopwatch) {
        $el = $script:uiStopwatch.Elapsed
        $mm = [int][math]::Floor($el.TotalMinutes)
        $ss = $el.Seconds
        $txtTimerStat.Text = [string]::Format($t.StatTime, ('{0:00}:{1:00}' -f $mm, $ss))
    } else {
        $txtTimerStat.Text = [string]::Format($t.StatTime, '00:00')
    }

    if ($sync.ProfilesTotal -gt 0) {
        $txtProfilesStat.Text = [string]::Format($t.StatProfiles, "$($sync.ProfilesDone) / $($sync.ProfilesTotal)")
    } else {
        $txtProfilesStat.Text = [string]::Format($t.StatProfiles, '—')
    }

    if ($sync.FreedMB -ge 0) {
        if ($sync.FreedMB -ge 1024) {
            $valStr = "~$([math]::Round(($sync.FreedMB / 1024), 2)) $($t.UnitGB)"
        } else {
            $valStr = "~$($sync.FreedMB) $($t.UnitMB)"
        }
        $txtFreedStat.Text = [string]::Format($t.StatFreed, $valStr)
    } else {
        $txtFreedStat.Text = [string]::Format($t.StatFreed, '—')
    }

    Set-StepVisual $step1Box $step1State $sync.Step1
    Set-StepVisual $step2Box $step2State $sync.Step2
    Set-StepVisual $step3Box $step3State $sync.Step3
    Set-StepVisual $step4Box $step4State $sync.Step4
}

function Apply-Language($lang) {
    $sync.Lang = $lang
    $t = $L[$lang]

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
    $chkHiber.Content       = $t.ChkHiber
    $chkProfiles.Content    = $t.ChkProfiles
    $chkVisuals.Content     = $t.ChkVisuals
    $chkBrowsers.Content    = $t.ChkBrowsers
    $chkHistory.Content     = $t.ChkHistory
    $chkSysClean.Content    = $t.ChkSysClean
    $chkWinSxS.Content      = $t.ChkWinSxS
    $chkNetPrint.Content    = $t.ChkNetPrint
    $chkSfcDism.Content     = $t.ChkSfcDism
    $chkRestartExp.Content  = $t.ChkRestartExp

    $chkRestore.ToolTip     = $t.TipRestore
    $chkWinUtil.ToolTip     = $t.TipWinUtil
    $chkPolicies.ToolTip    = $t.TipPolicies
    $chkProvisioned.ToolTip = $t.TipProvisioned
    $chkHiber.ToolTip       = $t.TipHiber
    $chkProfiles.ToolTip    = $t.TipProfiles
    $chkVisuals.ToolTip     = $t.TipVisuals
    $chkBrowsers.ToolTip    = $t.TipBrowsers
    $chkHistory.ToolTip     = $t.TipHistory
    $chkSysClean.ToolTip    = $t.TipSysClean
    $chkWinSxS.ToolTip      = $t.TipWinSxS
    $chkNetPrint.ToolTip    = $t.TipNetPrint
    $chkSfcDism.ToolTip     = $t.TipSfcDism
    $chkRestartExp.ToolTip  = $t.TipRestartExp

    $txtPostActLabel.Text   = $t.PostActLabel
    $postActPanel.ToolTip   = $t.TipPostAction
    $btnActNone.Content     = $t.PostActNone
    $btnActReboot.Content   = $t.PostActReboot
    $btnActShutdown.Content = $t.PostActShutdown
    $chkAutoSaveLog.Content = $t.ChkAutoSaveLog
    $chkAutoSaveLog.ToolTip = $t.TipAutoSaveLog

    $txtLogFilterLbl.Text   = $t.LogFilterLabel
    $btnLogAll.Content      = $t.LogFilterAll
    $btnLogCompact.Content  = $t.LogFilterCompact
    $btnLogSummary.Content  = $t.LogFilterSummary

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
                    $sync.OptHiber -or $sync.OptProfiles -or $sync.OptVisuals -or $sync.OptBrowsers -or
                    $sync.OptHistory -or $sync.OptSysClean -or $sync.OptWinSxS -or $sync.OptNetPrint -or
                    $sync.OptSfcDism -or $sync.OptRestartExplorer -or ($sync.PostAction -ne 'none'))
        if (-not $anyTask) {
            $sync.StatusKey  = 'StNoOpt'
            $sync.StatusArgs = @()
            Update-DynamicLabels
            return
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
    while ($sync.LogQueue.TryDequeue([ref]$item)) {
        if ($item -is [string]) {
            $entry = [pscustomobject]@{ Text = $item; Verbose = $false; Summary = $true }
        } else {
            $entry = $item
        }
        $script:uiLogEntries.Add($entry)
        if (Test-LogEntryVisible $entry) {
            $txtLog.AppendText("$($entry.Text)`r`n")
            $appended = $true
        }
    }
    if ($appended) { $txtLog.ScrollToEnd() }

    $prgMain.Value = $sync.Progress
    Update-DynamicLabels

    if (-not $sync.IsRunning) {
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
        OptHiber           = $sync.OptHiber
        OptProfiles        = $sync.OptProfiles
        OptVisuals         = $sync.OptVisuals
        OptBrowsers        = $sync.OptBrowsers
        OptHistory         = $sync.OptHistory
        OptSysClean        = $sync.OptSysClean
        OptWinSxS          = $sync.OptWinSxS
        OptNetPrint        = $sync.OptNetPrint
        OptSfcDism         = $sync.OptSfcDism
        OptRestartExplorer = $sync.OptRestartExplorer
        OptAutoSaveLog     = $sync.OptAutoSaveLog
        PostAction         = $sync.PostAction
        OptShutdown        = ($sync.PostAction -eq 'shutdown')
        LogFilter          = $sync.LogFilter
    }
    try {
        if (-not $srcPath -or -not (Test-Path -LiteralPath $srcPath)) { throw 'Source path unavailable' }
        $targetFile = Join-Path $srcPath 'settings.json'
        $jsonText   = $payload | ConvertTo-Json -Depth 2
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
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 600
        if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) {
            Start-Process 'explorer.exe'
        }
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
    if ($txtLog.Text) {
        try {
            [System.Windows.Clipboard]::SetText($txtLog.Text)
            $btnCopyLog.Content = $L[$sync.Lang].BtnCopied
            $copyTimer.Stop()
            $copyTimer.Start()
        } catch {}
    }
})

$btnSaveLog.Add_Click({
    if ($sync.LogAll.Count -eq 0 -and (-not $txtLog.Text)) { return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter   = 'Text files (*.txt)|*.txt|Log files (*.log)|*.log|All files (*.*)|*.*'
    $dlg.FileName = "AutoDebloaterUI_v${appVersion}_${pcName}_$((Get-Date).ToString('yyyyMMdd_HHmmss')).txt"
    if ($dlg.ShowDialog() -eq $true) {
        try {
            if ($sync.LogAll.Count -gt 0) {
                [System.IO.File]::WriteAllLines($dlg.FileName, $sync.LogAll, [System.Text.UTF8Encoding]::new($true))
            } else {
                [System.IO.File]::WriteAllText($dlg.FileName, $txtLog.Text, [System.Text.UTF8Encoding]::new($true))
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
            <TextBlock x:Name="UpdNote" Text="..." FontSize="11.5" Foreground="#9CA3AF" TextWrapping="Wrap" Margin="0,0,0,16"/>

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

    $btnYes = $dlg.FindName('BtnUpdYes')
    $btnNo  = $dlg.FindName('BtnUpdNo')
    $btnYes.Content = $t.UpdBtnYes
    $btnNo.Content  = $t.UpdBtnNo

    $btnYes.Add_Click({ $dlg.DialogResult = $true;  $dlg.Close() })
    $btnNo.Add_Click({  $dlg.DialogResult = $false; $dlg.Close() })

    return ($dlg.ShowDialog() -eq $true)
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

            $script:skipSelfCleanup = $true
            $escTarget = $res.Path.Replace("'", "''")
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName       = 'powershell.exe'
            $psi.Arguments      = "-NoProfile -WindowStyle Hidden -Command `"Start-Sleep -Milliseconds 900; Start-Process -FilePath '$escTarget'`""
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

function Start-AutoUpdate {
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
    $null = $script:updDlPs.AddScript($updateDownloadScript).AddArgument($repoOwner).AddArgument($repoName).AddArgument($script:availableUpdate.Tag).AddArgument($script:availableUpdate.VersionStr).AddArgument($appVersion).AddArgument($srcFullPath)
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
        if (Show-UpdatePrompt $script:availableUpdate) {
            Start-AutoUpdate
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
                if (Show-UpdatePrompt $res) {
                    Start-AutoUpdate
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
