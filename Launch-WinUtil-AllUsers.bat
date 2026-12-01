@echo off
chcp 65001 >nul
set "SELF=%~f0"
set "WORK_DIR=C:\ProgramData\WinUtilRunner"

:: 1. Проверка прав администратора
net session >nul 2>&1
if %errorLevel% neq 0 (
    powershell -NoProfile -WindowStyle Hidden -Command "Start-Process -FilePath $env:SELF -Verb RunAs"
    exit /b
)

:: 2. Самокопирование в C:\ProgramData (исходный файл на флешке или ПК не трогается)
if /i not "%~dp0"=="%WORK_DIR%\" (
    if not exist "%WORK_DIR%" mkdir "%WORK_DIR%" >nul 2>&1
    copy /y "%~f0" "%WORK_DIR%\run.bat" >nul
    if exist "%~dp0config.json" (
        copy /y "%~dp0config.json" "%WORK_DIR%\config.json" >nul
    ) else (
        if exist "%WORK_DIR%\config.json" del /f /q "%WORK_DIR%\config.json" >nul 2>&1
    )
    >"%WORK_DIR%\src_path.txt" echo %~dp0
    powershell -NoProfile -WindowStyle Hidden -Command "Start-Process -FilePath 'C:\ProgramData\WinUtilRunner\run.bat' -WindowStyle Hidden"
    exit /b
)

:: 3. Извлечение GUI-скрипта (UTF-8 с BOM для корректной кириллицы в PS 5.1)
set "TMP_PS1=%WORK_DIR%\WinUtil_GUI.ps1"
powershell -NoProfile -WindowStyle Hidden -Command "$f = Get-Content -LiteralPath $env:SELF -Encoding UTF8; $start = ($f | Select-String -Pattern '^###PS_START###$' | Select-Object -First 1).LineNumber; if ($start) { [System.IO.File]::WriteAllLines('%TMP_PS1%', $f[$start..($f.Count-1)], [System.Text.UTF8Encoding]::new($true)) }"

if not exist "%TMP_PS1%" (
    powershell -NoProfile -Command "Add-Type -AssemblyName PresentationFramework; [System.Windows.MessageBox]::Show('Failed to extract GUI script.', 'Error', 'OK', 'Error')"
    exit /b 1
)

:: 4. Запуск графического окна без чёрной консоли
powershell -NoProfile -WindowStyle Hidden -Command "Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File \"C:\ProgramData\WinUtilRunner\WinUtil_GUI.ps1\"' -WindowStyle Hidden"
exit /b

###PS_START###
Set-Location 'C:\'
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

$appVersion = '1.0'
$workDir    = 'C:\ProgramData\WinUtilRunner'
$cfgPath    = Join-Path $workDir 'config.json'
$hasConfig  = Test-Path -LiteralPath $cfgPath

# Автоопределение языка системы (RU для русской Windows, EN для всех остальных)
$uiIso       = [System.Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName.ToLower()
$initialLang = if ($uiIso -eq 'ru') { 'RU' } else { 'EN' }

# Определяем источник запуска: usb / network / local
$srcMode = 'local'
$srcFile = Join-Path $workDir 'src_path.txt'
if (Test-Path -LiteralPath $srcFile) {
    $srcPath = (Get-Content -LiteralPath $srcFile -TotalCount 1 -ErrorAction SilentlyContinue)
    if ($srcPath) {
        $srcPath = $srcPath.Trim()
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

# Словарь локализации (RU / EN)
$L = @{
    RU = @{
        Title           = 'WinUtil All-Users Optimizer'
        CfgAuto         = 'Режим WinUtil: Автоматический (найден config.json)'
        CfgInter        = 'Режим WinUtil: Интерактивный (config.json не найден)'
        BadgeUsb        = 'Запущено из C:\ProgramData — флешку можно вынимать'
        BadgeLocal      = 'Автономный режим (C:\ProgramData)'
        BadgeNet        = 'Сетевой запуск — автономная копия в C:\ProgramData'
        Step1Title      = '1. Система / WinUtil'
        Step2Title      = '2. Профили'
        Step3Title      = '3. Очистка диска'
        Step4Title      = '4. Выключение'
        StateWait       = 'Ожидание'
        StateRun        = 'Выполняется...'
        StateDone       = 'Готово'
        StateSkip       = 'Пропущено'
        StateCancel     = 'Отменено'
        OptHeader       = 'Параметры запуска'
        OptHint         = 'Наведите курсор на пункт (?) для подробного описания'
        PresetSafe      = 'Рекомендуемые'
        PresetFull      = 'Полный (IT)'
        PresetClean     = 'Только очистка'
        ChkRestore      = 'Создать точку восстановления системы перед началом'
        ChkWinUtil      = 'Запустить Chris Titus WinUtil (системный деблоат и оптимизация)'
        ChkHiber        = 'Отключить гибернацию и «Быстрый запуск» (powercfg /h off)'
        ChkProfiles     = 'Деблоат всех профилей (14 твиков, классическое ПКМ Win 11, автозагрузка)'
        ChkVisuals      = 'Упростить визуальные эффекты и анимации интерфейса (8 твиков)'
        ChkBrowsers     = 'Очистить Temp и кэш браузеров (Chrome, Edge, Brave, Opera, Vivaldi, Yandex, Firefox)'
        ChkHistory      = 'Удалить историю посещений браузеров (пароли и закладки сохраняются)'
        ChkSysClean     = 'Очистить Корзину всех пользователей, кэш Windows Update и Delivery Optimization'
        ChkShutdown     = 'Автоматически выключить ПК через 20 секунд после завершения'
        TipRestore      = "Создаёт контрольную точку восстановления Windows (Checkpoint-Computer) на диске C: перед внесением любых изменений в реестр.`n`nПозволяет в любой момент откатить системные настройки через «Восстановление системы». Если Windows не разрешит создание точки (например, точка уже создавалась за последние 24 часа), скрипт выведет предупреждение и продолжит работу."
        TipWinUtil      = "Проверяет доступ в интернет и запускает официальную утилиту Chris Titus WinUtil (автоматически по config.json, если файл лежит рядом, либо в интерактивном окне).`n`nЕсли интернета нет — шаг аккуратно пропускается без зависаний и ошибок."
        TipHiber        = "Выполняет команду powercfg /h off — полностью отключает режим гибернации и «Быстрый запуск» Windows, удаляя скрытый файл hiberfil.sys (обычно освобождает 3–12 ГБ на диске C:).`n`nПо умолчанию снято, чтобы не отключать гибернацию на личных ноутбуках."
        TipProfiles     = "Проходит по всем профилям в C:\Users (включая шаблон Default для новых пользователей) и применяет 14 твиков реестра:`n• отключает виджеты, кнопку Copilot, рекламу, советы и фоновые приложения;`n• возвращает классическое контекстное меню ПКМ в Windows 11;`n• удаляет из автозагрузки профиля OneDrive, Teams и автозапуск Edge."
        TipVisuals      = "Отключает лишние анимации окон и панели задач, тени значков, Aero Peek, уменьшает задержку меню и отключает отображение содержимого окна при перетаскивании (DragFullWindows = 0).`n`nОтлично ускоряет старые и офисные ПК, но меняет привычный вид интерфейса, поэтому по умолчанию снято."
        TipBrowsers     = "Закрывает поддерживаемые браузеры и очищает AppData\Local\Temp, а также временные кэши (Cache, Code Cache, GPUCache, ShaderCache, Service Worker / cache2) во всех профилях Windows для Chrome, Edge, Brave, Opera / Opera GX, Vivaldi, Yandex Browser и Firefox.`n`nПароли, закладки, история, куки и расширения НЕ удаляются."
        TipHistory      = "Удаляет файлы истории посещений (History, Visited Links, Top Sites, Media History) в браузерах на движке Chromium (Chrome, Edge, Brave, Opera, Vivaldi, Yandex) во всех профилях.`n`nПароли, закладки и куки остаются на месте. История Firefox не затрагивается, так как хранится в одном файле с закладками (places.sqlite)."
        TipSysClean     = "Выполняет системную очистку диска C::`n• очищает Корзину всех пользователей;`n• кратковременно останавливает службы обновлений и очищает кэш Windows Update (SoftwareDistribution\Download);`n• очищает кэш оптимизации доставки (Delivery Optimization).`n`nЛичные документы пользователей не затрагиваются."
        TipShutdown     = "После завершения всех этапов запускает 20-секундный таймер выключения ПК, чтобы все изменения реестра гарантированно вступили в силу.`n`nВ течение 20 секунд выключение можно отменить одной кнопкой. По умолчанию снято для безопасного запуска на рабочих и домашних ПК."
        StatProfiles    = 'Профили: {0}'
        StatFreed       = 'Освобождено: {0}'
        UnitMB          = 'МБ'
        UnitGB          = 'ГБ'
        BtnStart        = 'Запустить'
        BtnRunning      = 'Выполняется...'
        BtnFinished     = 'Завершено'
        BtnCopyLog      = 'Копировать лог'
        BtnCopied       = 'Скопировано!'
        BtnSaveLog      = 'Сохранить лог'
        BtnClose        = 'Закрыть'
        BtnCancelShut   = 'Отменить выключение ({0}с)'
        StReady         = 'Готов к работе. Выберите пресет или пункты и нажмите «Запустить».'
        StNoOpt         = 'Не выбран ни один пункт. Отметьте нужные опции и нажмите «Запустить».'
        StRestore       = 'Этап 1/3: Создание точки восстановления системы...'
        StStep1         = 'Этап 1/3: Запуск Chris Titus WinUtil...'
        StHiber         = 'Этап 1/3: Отключение гибернации (powercfg /h off)...'
        StStep2Scan     = 'Этап 2/3: Сканирование профилей пользователей...'
        StStep2Prof     = 'Этап 2/3: Профиль [{0}] ({1} из {2})...'
        StStep3         = 'Этап 3/3: Очистка Корзины и кэша Windows Update...'
        StDoneShut      = 'Готово! Выключение ПК через {0} сек...'
        StDoneStay      = 'Все выбранные задачи успешно выполнены!'
        StShutNow       = 'Выключение компьютера...'
        StShutCancel    = 'Выключение отменено. Можно сохранить лог или закрыть окно.'
        StLogSaved      = 'Лог сохранён: {0}'
        LogShutCancel   = 'Выключение ПК отменено пользователем.'
        LogRestoreStart = '[1/3] Создание точки восстановления Windows...'
        LogRestoreOk    = '  [OK] Точка восстановления успешно создана.'
        LogRestoreWarn  = '  [WARN] Не удалось создать точку восстановления: {0}'
        LogWinCheckNet  = '[1/3] Проверка подключения к christitus.com...'
        LogWinNoNet     = '  [WARN] Нет доступа к christitus.com (нет сети или блокировка). WinUtil пропущен.'
        LogWinAuto      = '[1/3] Запуск WinUtil в авторежиме по config.json...'
        LogWinInter     = '[1/3] config.json не найден — запуск WinUtil в интерактивном окне...'
        LogHiber        = '[1/3] Отключение гибернации и быстрого запуска (powercfg /h off)...'
        LogStep1Skip    = '[1/3] Системный этап (точка восстановления, WinUtil, гибернация) пропущен.'
        LogCloseBr      = '[2/3] Закрытие открытых браузеров перед очисткой...'
        LogProfCount    = '[2/3] Найдено профилей для обработки: {0}'
        LogProfClean    = '  -> [{0}] очистка Temp и данных браузеров...'
        LogProfSkip     = '     [SKIP] [{0}] куст реестра занят или нет доступа'
        LogProfOk       = '     [OK] [{0}]: твиков {1}/{2}, удалено автозагрузок: {3}'
        LogProfUserSkip = '[2/3] Обработка профилей и браузеров пропущена пользователем.'
        LogRecycle      = '[3/3] Очистка Корзины всех пользователей...'
        LogWU           = '[3/3] Очистка кэша Windows Update...'
        LogDO           = '[3/3] Очистка кэша Delivery Optimization...'
        LogSysSkip      = '[3/3] Системная очистка диска пропущена пользователем.'
        LogDone         = 'Готово! Освобождено места на диске C: ~{0}'
    }
    EN = @{
        Title           = 'WinUtil All-Users Optimizer'
        CfgAuto         = 'WinUtil mode: Automatic (config.json found)'
        CfgInter        = 'WinUtil mode: Interactive (config.json not found)'
        BadgeUsb        = 'Running from C:\ProgramData — safe to remove USB'
        BadgeLocal      = 'Standalone mode (C:\ProgramData)'
        BadgeNet        = 'Network launch — running locally from C:\ProgramData'
        Step1Title      = '1. System / WinUtil'
        Step2Title      = '2. Profiles'
        Step3Title      = '3. Disk Cleanup'
        Step4Title      = '4. Shutdown'
        StateWait       = 'Waiting'
        StateRun        = 'Running...'
        StateDone       = 'Done'
        StateSkip       = 'Skipped'
        StateCancel     = 'Cancelled'
        OptHeader       = 'Execution Options'
        OptHint         = 'Hover over an option (?) to view details'
        PresetSafe      = 'Recommended'
        PresetFull      = 'Full (IT)'
        PresetClean     = 'Cleanup Only'
        ChkRestore      = 'Create a System Restore Point before making changes'
        ChkWinUtil      = 'Run Chris Titus WinUtil (system-wide debloat & optimization)'
        ChkHiber        = 'Disable Hibernation and Fast Startup (powercfg /h off)'
        ChkProfiles     = 'Debloat all user profiles (14 tweaks, Win 11 classic menu, startup cleanup)'
        ChkVisuals      = 'Simplify UI animations and visual effects (8 tweaks)'
        ChkBrowsers     = 'Clean Temp & browser cache (Chrome, Edge, Brave, Opera, Vivaldi, Yandex, Firefox)'
        ChkHistory      = 'Clear browsing history (keeps saved passwords and bookmarks)'
        ChkSysClean     = 'Empty Recycle Bin for all users, Windows Update & Delivery Optimization cache'
        ChkShutdown     = 'Automatically shut down PC 20 seconds after completion'
        TipRestore      = "Creates a Windows System Restore Point (Checkpoint-Computer) on drive C: before applying any registry tweaks.`n`nAllows rolling back system changes via System Restore at any time. If Windows blocks creation (e.g., 24-hour cooldown), a warning is logged and execution continues safely."
        TipWinUtil      = "Checks internet connectivity and runs the official Chris Titus WinUtil script (auto mode via config.json if present next to the script, otherwise interactive).`n`nIf the PC is offline, this step is cleanly skipped without hanging."
        TipHiber        = "Runs powercfg /h off to disable Hibernation and Fast Startup, deleting hiberfil.sys (typically frees 3–12 GB on drive C:).`n`nUnchecked by default to preserve hibernation on personal laptops."
        TipProfiles     = "Iterates through all profiles in C:\Users (including the Default template for future users) and applies 14 registry tweaks:`n• disables Widgets, Copilot button, Windows ads, tips, and background apps;`n• restores the classic Windows 11 right-click context menu;`n• removes OneDrive, Teams, and Edge auto-launch from user startup."
        TipVisuals      = "Disables extra window/taskbar animations, icon shadows, Aero Peek, lowers menu delay, and disables showing window contents while dragging (DragFullWindows = 0).`n`nGreat for older or office PCs, but noticeably changes UI feel, so it is unchecked by default."
        TipBrowsers     = "Closes supported browsers and clears AppData\Local\Temp plus temporary caches (Cache, Code Cache, GPUCache, ShaderCache, Service Worker / cache2) across all Windows profiles for Chrome, Edge, Brave, Opera / Opera GX, Vivaldi, Yandex Browser, and Firefox.`n`nSaved passwords, bookmarks, history, cookies, and extensions are NOT deleted."
        TipHistory      = "Deletes browsing history files (History, Visited Links, Top Sites, Media History) in Chromium-based browsers (Chrome, Edge, Brave, Opera, Vivaldi, Yandex) across all profiles.`n`nPasswords, bookmarks, and cookies remain intact. Firefox history is intentionally skipped because Firefox merges history and bookmarks in places.sqlite."
        TipSysClean     = "Performs system-wide cleanup on drive C::`n• empties the Recycle Bin for all users;`n• briefly stops update services to clear downloaded Windows Update files (SoftwareDistribution\Download);`n• clears the Delivery Optimization cache.`n`nPersonal user documents and files are never touched."
        TipShutdown     = "Starts a 20-second shutdown countdown after all stages finish so registry changes take full effect.`n`nYou can cancel the shutdown during the countdown with one click. Unchecked by default for safe use on personal and work PCs."
        StatProfiles    = 'Profiles: {0}'
        StatFreed       = 'Freed: {0}'
        UnitMB          = 'MB'
        UnitGB          = 'GB'
        BtnStart        = 'Start'
        BtnRunning      = 'Running...'
        BtnFinished     = 'Finished'
        BtnCopyLog      = 'Copy Log'
        BtnCopied       = 'Copied!'
        BtnSaveLog      = 'Save Log'
        BtnClose        = 'Close'
        BtnCancelShut   = 'Cancel Shutdown ({0}s)'
        StReady         = 'Ready. Pick a preset or options and click "Start".'
        StNoOpt         = 'No options selected. Check at least one task and click "Start".'
        StRestore       = 'Stage 1/3: Creating System Restore Point...'
        StStep1         = 'Stage 1/3: Running Chris Titus WinUtil...'
        StHiber         = 'Stage 1/3: Disabling Hibernation (powercfg /h off)...'
        StStep2Scan     = 'Stage 2/3: Scanning user profiles...'
        StStep2Prof     = 'Stage 2/3: Profile [{0}] ({1} of {2})...'
        StStep3         = 'Stage 3/3: Cleaning Recycle Bin & Windows Update cache...'
        StDoneShut      = 'Done! Shutting down PC in {0}s...'
        StDoneStay      = 'All selected tasks completed successfully!'
        StShutNow       = 'Shutting down PC...'
        StShutCancel    = 'Shutdown cancelled. You can save the log or close the window.'
        StLogSaved      = 'Log saved: {0}'
        LogShutCancel   = 'PC shutdown cancelled by user.'
        LogRestoreStart = '[1/3] Creating Windows System Restore Point...'
        LogRestoreOk    = '  [OK] System Restore Point created successfully.'
        LogRestoreWarn  = '  [WARN] Could not create Restore Point: {0}'
        LogWinCheckNet  = '[1/3] Checking connection to christitus.com...'
        LogWinNoNet     = '  [WARN] Cannot reach christitus.com (offline or blocked). Skipping WinUtil.'
        LogWinAuto      = '[1/3] Starting WinUtil in auto mode with config.json...'
        LogWinInter     = '[1/3] config.json not found — starting WinUtil in interactive mode...'
        LogHiber        = '[1/3] Disabling Hibernation and Fast Startup (powercfg /h off)...'
        LogStep1Skip    = '[1/3] System stage (Restore Point, WinUtil, Hibernation) skipped.'
        LogCloseBr      = '[2/3] Closing open browsers before cleanup...'
        LogProfCount    = '[2/3] Profiles found: {0}'
        LogProfClean    = '  -> [{0}] cleaning Temp and browser data...'
        LogProfSkip     = '     [SKIP] [{0}] registry hive locked or access denied'
        LogProfOk       = '     [OK] [{0}]: tweaks {1}/{2}, startup entries removed: {3}'
        LogProfUserSkip = '[2/3] Profile & browser processing skipped by user.'
        LogRecycle      = '[3/3] Emptying Recycle Bin for all users...'
        LogWU           = '[3/3] Cleaning Windows Update cache...'
        LogDO           = '[3/3] Cleaning Delivery Optimization cache...'
        LogSysSkip      = '[3/3] System disk cleanup skipped by user.'
        LogDone         = 'Done! Space freed on drive C: ~{0}'
    }
}

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="WinUtil All-Users Optimizer"
        Width="800" Height="700" MinWidth="700" MinHeight="600"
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
                        <TextBlock Text="{Binding}" TextWrapping="Wrap" MaxWidth="420" LineHeight="18"/>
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
            <Setter Property="Padding" Value="16,8"/>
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
            <Setter Property="Padding" Value="13,8"/>
            <Setter Property="FontSize" Value="12.5"/>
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
            <Setter Property="Padding" Value="4,2.5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="ToolTipService.InitialShowDelay" Value="250"/>
            <Setter Property="ToolTipService.ShowDuration" Value="20000"/>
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

    <Grid Margin="16,14,16,10">
        <Grid.RowDefinitions>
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
        <Grid Grid.Row="0" Margin="0,0,0,10">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>

            <StackPanel Grid.Column="0">
                <TextBlock Text="WinUtil All-Users Optimizer" FontSize="19" FontWeight="Bold" Foreground="#F9FAFB"/>
                <TextBlock x:Name="TxtConfigStatus" Text="..." FontSize="11.5" Foreground="#9CA3AF" Margin="0,2,0,0"/>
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

        <!-- 4 индикатора этапов -->
        <UniformGrid Grid.Row="1" Columns="4" Margin="0,0,0,10">
            <Border x:Name="Step1Box" Background="#1A1D24" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="6" Padding="10,7" Margin="0,0,5,0">
                <StackPanel>
                    <TextBlock x:Name="Step1Title" Text="..." FontSize="12" FontWeight="SemiBold" Foreground="#F3F4F6"/>
                    <TextBlock x:Name="Step1State" Text="..." FontSize="11" Foreground="#9CA3AF" Margin="0,1,0,0"/>
                </StackPanel>
            </Border>
            <Border x:Name="Step2Box" Background="#1A1D24" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="6" Padding="10,7" Margin="3,0,3,0">
                <StackPanel>
                    <TextBlock x:Name="Step2Title" Text="..." FontSize="12" FontWeight="SemiBold" Foreground="#F3F4F6"/>
                    <TextBlock x:Name="Step2State" Text="..." FontSize="11" Foreground="#9CA3AF" Margin="0,1,0,0"/>
                </StackPanel>
            </Border>
            <Border x:Name="Step3Box" Background="#1A1D24" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="6" Padding="10,7" Margin="3,0,3,0">
                <StackPanel>
                    <TextBlock x:Name="Step3Title" Text="..." FontSize="12" FontWeight="SemiBold" Foreground="#F3F4F6"/>
                    <TextBlock x:Name="Step3State" Text="..." FontSize="11" Foreground="#9CA3AF" Margin="0,1,0,0"/>
                </StackPanel>
            </Border>
            <Border x:Name="Step4Box" Background="#1A1D24" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="6" Padding="10,7" Margin="5,0,0,0">
                <StackPanel>
                    <TextBlock x:Name="Step4Title" Text="..." FontSize="12" FontWeight="SemiBold" Foreground="#F3F4F6"/>
                    <TextBlock x:Name="Step4State" Text="..." FontSize="11" Foreground="#9CA3AF" Margin="0,1,0,0"/>
                </StackPanel>
            </Border>
        </UniformGrid>

        <!-- Блок опций + быстрые пресеты -->
        <Border Grid.Row="2" Style="{StaticResource CardBorder}" Margin="0,0,0,10">
            <StackPanel>
                <Grid Margin="4,0,2,6">
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="*"/>
                        <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock x:Name="TxtOptionsHeader" Grid.Column="0" Text="..." FontSize="12" FontWeight="SemiBold" Foreground="#9CA3AF" VerticalAlignment="Center"/>
                    <StackPanel Grid.Column="2" Orientation="Horizontal">
                        <Button x:Name="BtnPresetSafe" Style="{StaticResource PresetButton}" Content="Recommended" Margin="0,0,5,0"/>
                        <Button x:Name="BtnPresetFull" Style="{StaticResource PresetButton}" Content="Full (IT)" Margin="0,0,5,0"/>
                        <Button x:Name="BtnPresetClean" Style="{StaticResource PresetButton}" Content="Cleanup Only"/>
                    </StackPanel>
                </Grid>
                <CheckBox x:Name="ChkRestore"  Style="{StaticResource ModernCheckBox}" IsChecked="True"/>
                <CheckBox x:Name="ChkWinUtil"  Style="{StaticResource ModernCheckBox}" IsChecked="True"/>
                <CheckBox x:Name="ChkHiber"    Style="{StaticResource ModernCheckBox}" IsChecked="False"/>
                <CheckBox x:Name="ChkProfiles" Style="{StaticResource ModernCheckBox}" IsChecked="True"/>
                <CheckBox x:Name="ChkVisuals"  Style="{StaticResource ModernCheckBox}" IsChecked="False"/>
                <CheckBox x:Name="ChkBrowsers" Style="{StaticResource ModernCheckBox}" IsChecked="True"/>
                <CheckBox x:Name="ChkHistory"  Style="{StaticResource ModernCheckBox}" IsChecked="False"/>
                <CheckBox x:Name="ChkSysClean" Style="{StaticResource ModernCheckBox}" IsChecked="True"/>
                <CheckBox x:Name="ChkShutdown" Style="{StaticResource ModernCheckBox}" IsChecked="False"/>
            </StackPanel>
        </Border>

        <!-- Итоговая плашка статистики -->
        <Border Grid.Row="3" Style="{StaticResource CardBorder}" Margin="0,0,0,8" Padding="12,8">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="TxtStatus" Grid.Column="0" Text="..."
                           FontSize="12.5" Foreground="#D1D5DB" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"/>
                <Border Grid.Column="1" Background="#111318" CornerRadius="5" Padding="9,3" Margin="10,0,6,0">
                    <TextBlock x:Name="TxtProfilesStat" Text="..." FontSize="11.5" FontWeight="SemiBold" Foreground="#93C5FD"/>
                </Border>
                <Border Grid.Column="2" Background="#111318" CornerRadius="5" Padding="9,3">
                    <TextBlock x:Name="TxtFreedStat" Text="..." FontSize="11.5" FontWeight="SemiBold" Foreground="#86EFAC"/>
                </Border>
            </Grid>
        </Border>

        <!-- Прогресс-бар -->
        <ProgressBar x:Name="PrgMain" Grid.Row="4" Style="{StaticResource ModernProgressBar}" Minimum="0" Maximum="100" Value="0" Margin="0,0,0,8"/>

        <!-- Живой лог -->
        <Border Grid.Row="5" Background="#0B0D12" BorderBrush="#2A2F3A" BorderThickness="1" CornerRadius="8" Padding="8">
            <TextBox x:Name="TxtLog" Background="Transparent" BorderThickness="0"
                     Foreground="#CBD5E1" FontFamily="Consolas" FontSize="11.5"
                     IsReadOnly="True" TextWrapping="Wrap"
                     VerticalScrollBarVisibility="Auto" AcceptsReturn="True"/>
        </Border>

        <!-- Кнопки управления -->
        <Grid Grid.Row="6" Margin="0,10,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>

            <Button x:Name="BtnStart" Grid.Column="0" Style="{StaticResource ModernButton}" Content="Start"/>

            <StackPanel Grid.Column="2" Orientation="Horizontal">
                <Button x:Name="BtnCopyLog" Style="{StaticResource SecondaryButton}" Content="Copy Log" Margin="0,0,6,0"/>
                <Button x:Name="BtnSaveLog" Style="{StaticResource SecondaryButton}" Content="Save Log" Margin="0,0,6,0"/>
                <Button x:Name="BtnCancelShutdown" Style="{StaticResource DangerButton}" Content="Cancel Shutdown" Visibility="Collapsed"/>
                <Button x:Name="BtnClose" Style="{StaticResource SecondaryButton}" Content="Close"/>
            </StackPanel>
        </Grid>

        <!-- Нижняя строка: подсказка + версия в уголке -->
        <Grid Grid.Row="7" Margin="2,6,2,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <TextBlock x:Name="TxtOptionsHint" Grid.Column="0" Text="..." FontSize="11" Foreground="#6B7280" VerticalAlignment="Center"/>
            <TextBlock x:Name="TxtVersion" Grid.Column="1" Text="v1.0" FontSize="11" FontWeight="SemiBold" Foreground="#6B7280" VerticalAlignment="Center"/>
        </Grid>
    </Grid>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [System.Windows.Markup.XamlReader]::Load($reader)

$txtConfigStatus  = $window.FindName('TxtConfigStatus')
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
$txtVersion       = $window.FindName('TxtVersion')
$btnPresetSafe    = $window.FindName('BtnPresetSafe')
$btnPresetFull    = $window.FindName('BtnPresetFull')
$btnPresetClean   = $window.FindName('BtnPresetClean')
$chkRestore       = $window.FindName('ChkRestore')
$chkWinUtil       = $window.FindName('ChkWinUtil')
$chkHiber         = $window.FindName('ChkHiber')
$chkProfiles      = $window.FindName('ChkProfiles')
$chkVisuals       = $window.FindName('ChkVisuals')
$chkBrowsers      = $window.FindName('ChkBrowsers')
$chkHistory       = $window.FindName('ChkHistory')
$chkSysClean      = $window.FindName('ChkSysClean')
$chkShutdown      = $window.FindName('ChkShutdown')
$txtStatus        = $window.FindName('TxtStatus')
$txtProfilesStat  = $window.FindName('TxtProfilesStat')
$txtFreedStat     = $window.FindName('TxtFreedStat')
$prgMain          = $window.FindName('PrgMain')
$txtLog           = $window.FindName('TxtLog')
$btnStart         = $window.FindName('BtnStart')
$btnCopyLog       = $window.FindName('BtnCopyLog')
$btnSaveLog       = $window.FindName('BtnSaveLog')
$btnCancelShut    = $window.FindName('BtnCancelShutdown')
$btnClose         = $window.FindName('BtnClose')

$txtVersion.Text = "v$appVersion"
$allCheckboxes = @($chkRestore, $chkWinUtil, $chkHiber, $chkProfiles, $chkVisuals, $chkBrowsers, $chkHistory, $chkSysClean, $chkShutdown)
$allPresets    = @($btnPresetSafe, $btnPresetFull, $btnPresetClean)

# Кэш кистей для быстрого обновления UI
$bc = [System.Windows.Media.BrushConverter]::new()
$brushes = @{
    WaitBg    = $bc.ConvertFromString('#1A1D24'); WaitBd   = $bc.ConvertFromString('#2A2F3A'); WaitFg   = $bc.ConvertFromString('#9CA3AF')
    RunBg     = $bc.ConvertFromString('#172554'); RunBd    = $bc.ConvertFromString('#3B82F6'); RunFg    = $bc.ConvertFromString('#93C5FD')
    DoneBg    = $bc.ConvertFromString('#122B1E'); DoneBd   = $bc.ConvertFromString('#22C55E'); DoneFg   = $bc.ConvertFromString('#86EFAC')
    SkipFg    = $bc.ConvertFromString('#6B7280')
    CancelBg  = $bc.ConvertFromString('#2E1F14'); CancelBd = $bc.ConvertFromString('#F59E0B'); CancelFg = $bc.ConvertFromString('#FCD34D')
    BlueAct   = $bc.ConvertFromString('#2563EB'); White    = $bc.ConvertFromString('#FFFFFF'); Transp   = [System.Windows.Media.Brushes]::Transparent
    LocalBg   = $bc.ConvertFromString('#172033'); LocalBd  = $bc.ConvertFromString('#2B3F66'); LocalDot = $bc.ConvertFromString('#60A5FA'); LocalFg = $bc.ConvertFromString('#93C5FD')
}

# Визуальный стиль плашки источника
if ($srcMode -ne 'usb') {
    $badgeSource.Background    = $brushes.LocalBg
    $badgeSource.BorderBrush   = $brushes.LocalBd
    $badgeDot.Fill             = $brushes.LocalDot
    $txtSourceBadge.Foreground = $brushes.LocalFg
}

# Общее состояние между UI и фоновым потоком
$sync = [hashtable]::Synchronized(@{
    AppVersion      = $appVersion
    Lang            = $initialLang
    Dict            = $L
    LogQueue        = [System.Collections.Concurrent.ConcurrentQueue[string]]::new()
    Progress        = 0
    StatusKey       = 'StReady'
    StatusArgs      = @()
    Step1           = 'wait'
    Step2           = 'wait'
    Step3           = 'wait'
    Step4           = 'wait'
    ProfilesDone    = 0
    ProfilesTotal   = 0
    FreedMB         = -1.0
    IsRunning       = $false
    IsFinished      = $false
    HasConfig       = $hasConfig
    CfgPath         = $cfgPath
    OptRestore      = $true
    OptWinUtil      = $true
    OptHiber        = $false
    OptProfiles     = $true
    OptVisuals      = $false
    OptBrowsers     = $true
    OptHistory      = $false
    OptSysClean     = $true
    OptShutdown     = $false
    ActiveProc      = $null
})

$script:shutSeconds      = 20
$script:shutActive       = $false
$script:cleanupTriggered = $false
$script:workerPs         = $null
$script:workerHandle     = $null

function Invoke-SelfCleanup {
    if ($script:cleanupTriggered) { return }
    $script:cleanupTriggered = $true
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = 'cmd.exe'
    $psi.Arguments = '/c timeout /t 2 /nobreak >nul & rmdir /s /q C:\ProgramData\WinUtilRunner'
    $psi.WindowStyle = [System.Diagnostics.ProcessWindowStyle]::Hidden
    $psi.CreateNoWindow = $true
    [System.Diagnostics.Process]::Start($psi) | Out-Null
}

function Set-StepVisual($box, $lbl, $state) {
    $t = $L[$sync.Lang]
    switch ($state) {
        'wait' {
            $box.Background  = $brushes.WaitBg
            $box.BorderBrush = $brushes.WaitBd
            $lbl.Foreground  = $brushes.WaitFg
            $lbl.Text        = $t.StateWait
        }
        'run' {
            $box.Background  = $brushes.RunBg
            $box.BorderBrush = $brushes.RunBd
            $lbl.Foreground  = $brushes.RunFg
            $lbl.Text        = $t.StateRun
        }
        'done' {
            $box.Background  = $brushes.DoneBg
            $box.BorderBrush = $brushes.DoneBd
            $lbl.Foreground  = $brushes.DoneFg
            $lbl.Text        = $t.StateDone
        }
        'skip' {
            $box.Background  = $brushes.WaitBg
            $box.BorderBrush = $brushes.WaitBd
            $lbl.Foreground  = $brushes.SkipFg
            $lbl.Text        = $t.StateSkip
        }
        'cancel' {
            $box.Background  = $brushes.CancelBg
            $box.BorderBrush = $brushes.CancelBd
            $lbl.Foreground  = $brushes.CancelFg
            $lbl.Text        = $t.StateCancel
        }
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
    $txtConfigStatus.Text = if ($hasConfig) { $t.CfgAuto } else { $t.CfgInter }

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

    $step1Title.Text       = $t.Step1Title
    $step2Title.Text       = $t.Step2Title
    $step3Title.Text       = $t.Step3Title
    $step4Title.Text       = $t.Step4Title
    $txtOptionsHeader.Text = $t.OptHeader
    $txtOptionsHint.Text   = $t.OptHint

    $btnPresetSafe.Content  = $t.PresetSafe
    $btnPresetFull.Content  = $t.PresetFull
    $btnPresetClean.Content = $t.PresetClean

    $chkRestore.Content    = $t.ChkRestore
    $chkWinUtil.Content    = $t.ChkWinUtil
    $chkHiber.Content      = $t.ChkHiber
    $chkProfiles.Content   = $t.ChkProfiles
    $chkVisuals.Content    = $t.ChkVisuals
    $chkBrowsers.Content   = $t.ChkBrowsers
    $chkHistory.Content    = $t.ChkHistory
    $chkSysClean.Content   = $t.ChkSysClean
    $chkShutdown.Content   = $t.ChkShutdown

    $chkRestore.ToolTip    = $t.TipRestore
    $chkWinUtil.ToolTip    = $t.TipWinUtil
    $chkHiber.ToolTip      = $t.TipHiber
    $chkProfiles.ToolTip   = $t.TipProfiles
    $chkVisuals.ToolTip    = $t.TipVisuals
    $chkBrowsers.ToolTip   = $t.TipBrowsers
    $chkHistory.ToolTip    = $t.TipHistory
    $chkSysClean.ToolTip   = $t.TipSysClean
    $chkShutdown.ToolTip   = $t.TipShutdown

    $btnCopyLog.Content    = $t.BtnCopyLog
    $btnSaveLog.Content    = $t.BtnSaveLog
    $btnClose.Content      = $t.BtnClose

    if ($sync.IsRunning) {
        $btnStart.Content = $t.BtnRunning
    } elseif ($sync.IsFinished) {
        $btnStart.Content = $t.BtnFinished
    } else {
        $btnStart.Content = $t.BtnStart
    }

    if ($script:shutActive) {
        $btnCancelShut.Content = [string]::Format($t.BtnCancelShut, $script:shutSeconds)
    }

    Update-DynamicLabels
}

function Apply-Preset($mode) {
    if ($sync.IsRunning -or $sync.IsFinished) { return }
    switch ($mode) {
        'safe' {
            $chkRestore.IsChecked  = $true
            $chkWinUtil.IsChecked  = $true
            $chkHiber.IsChecked    = $false
            $chkProfiles.IsChecked = $true
            $chkVisuals.IsChecked  = $false
            $chkBrowsers.IsChecked = $true
            $chkHistory.IsChecked  = $false
            $chkSysClean.IsChecked = $true
            $chkShutdown.IsChecked = $false
        }
        'full' {
            $chkRestore.IsChecked  = $true
            $chkWinUtil.IsChecked  = $true
            $chkHiber.IsChecked    = $true
            $chkProfiles.IsChecked = $true
            $chkVisuals.IsChecked  = $true
            $chkBrowsers.IsChecked = $true
            $chkHistory.IsChecked  = $true
            $chkSysClean.IsChecked = $true
            $chkShutdown.IsChecked = $true
        }
        'clean' {
            $chkRestore.IsChecked  = $false
            $chkWinUtil.IsChecked  = $false
            $chkHiber.IsChecked    = $false
            $chkProfiles.IsChecked = $false
            $chkVisuals.IsChecked  = $false
            $chkBrowsers.IsChecked = $true
            $chkHistory.IsChecked  = $false
            $chkSysClean.IsChecked = $true
            $chkShutdown.IsChecked = $false
        }
    }
}

# Рабочий блок (выполняется в фоновом Runspace)
$workerScript = {
    param($sync)

    function Get-Tr($key) {
        return $sync.Dict[$sync.Lang][$key]
    }

    function Write-Log($msg) {
        $ts = (Get-Date).ToString('HH:mm:ss')
        $sync.LogQueue.Enqueue("[$ts] $msg")
    }

    function Set-RegVal {
        param([string]$RegPath, [string]$Name, [string]$Value, [string]$Type = 'REG_DWORD')
        reg add "$RegPath" /v "$Name" /t "$Type" /d "$Value" /f >$null 2>&1
        return ($LASTEXITCODE -eq 0)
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

    try {
        $freeBefore = (Get-PSDrive C -ErrorAction SilentlyContinue).Free

        # --- ЭТАП 1: Точка восстановления + WinUtil + Гибернация ---
        if ($sync.OptRestore -or $sync.OptWinUtil -or $sync.OptHiber) {
            $sync.Step1    = 'run'
            $sync.Progress = 4

            if ($sync.OptRestore) {
                $sync.StatusKey  = 'StRestore'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogRestoreStart')
                try {
                    Enable-ComputerRestore -Drive 'C:\' -ErrorAction SilentlyContinue
                    Checkpoint-Computer -Description "WinUtil All-Users Optimizer v$($sync.AppVersion)" -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
                    Write-Log (Get-Tr 'LogRestoreOk')
                } catch {
                    Write-Log ([string]::Format((Get-Tr 'LogRestoreWarn'), $_.Exception.Message))
                }
                $sync.Progress = 10
            }

            if ($sync.OptWinUtil) {
                $sync.StatusKey  = 'StStep1'
                $sync.StatusArgs = @()
                Write-Log (Get-Tr 'LogWinCheckNet')

                if (Test-WebAvailable 'https://christitus.com/win') {
                    if ($sync.HasConfig) {
                        Write-Log (Get-Tr 'LogWinAuto')
                        $psi = New-Object System.Diagnostics.ProcessStartInfo
                        $psi.FileName = 'powershell.exe'
                        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -Command `"& { & ([scriptblock]::Create((irm 'https://christitus.com/win'))) -Config '$($sync.CfgPath)' -Run } *>&1`""
                        $psi.UseShellExecute = $false
                        $psi.RedirectStandardOutput = $true
                        $psi.CreateNoWindow = $true
                        $proc = [System.Diagnostics.Process]::Start($psi)
                        $sync.ActiveProc = $proc
                        while (-not $proc.StandardOutput.EndOfStream) {
                            $line = $proc.StandardOutput.ReadLine()
                            if ($line -and $line.Trim()) { Write-Log "  $line" }
                        }
                        $proc.WaitForExit()
                        $sync.ActiveProc = $null
                    } else {
                        Write-Log (Get-Tr 'LogWinInter')
                        $proc = Start-Process powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -Command `"irm 'https://christitus.com/win' | iex`"" -PassThru
                        $sync.ActiveProc = $proc
                        $proc.WaitForExit()
                        $sync.ActiveProc = $null
                    }
                } else {
                    Write-Log (Get-Tr 'LogWinNoNet')
                }
                $sync.Progress = 22
            }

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

        # --- ЭТАП 2: Профили (твики, анимации, Temp, кэш и история браузеров) ---
        if ($sync.OptProfiles -or $sync.OptVisuals -or $sync.OptBrowsers -or $sync.OptHistory) {
            $sync.Step2      = 'run'
            $sync.StatusKey  = 'StStep2Scan'
            $sync.StatusArgs = @()

            if ($sync.OptBrowsers -or $sync.OptHistory) {
                Write-Log (Get-Tr 'LogCloseBr')
                Stop-Process -Name chrome, msedge, brave, opera, vivaldi, browser, firefox -Force -ErrorAction SilentlyContinue
            }

            $excluded        = @('Public', 'All Users', 'Default User')
            $profiles        = @(Get-ChildItem 'C:\Users' -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $excluded -notcontains $_.Name })
            $cimProfiles     = Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue
            $cacheSubDirs    = @('Cache', 'Code Cache', 'GPUCache', 'Service Worker\CacheStorage', 'Service Worker\ScriptCache')
            $historyFiles    = @('History', 'History-journal', 'Visited Links', 'Top Sites', 'Top Sites-journal', 'Media History', 'Media History-journal')
            $ffCacheSubDirs  = @('cache2', 'startupCache', 'jumpListCache', 'thumbnails')

            $sync.ProfilesTotal = $profiles.Count
            $sync.ProfilesDone  = 0
            Write-Log ([string]::Format((Get-Tr 'LogProfCount'), $profiles.Count))

            $idx = 0
            foreach ($profile in $profiles) {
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

                    # Chromium-браузеры со стандартной структурой User Data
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
                                if (Test-Path -LiteralPath $rcPath) {
                                    cmd /c "rd /s /q `"$rcPath`"" >$null 2>&1
                                }
                            }
                        }
                        $bProfiles = Get-ChildItem -LiteralPath $bRoot -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'Default' -or $_.Name -like 'Profile *' }
                        foreach ($bp in $bProfiles) {
                            if ($sync.OptBrowsers) {
                                foreach ($sub in $cacheSubDirs) {
                                    $target = Join-Path $bp.FullName $sub
                                    if (Test-Path -LiteralPath $target) {
                                        cmd /c "rd /s /q `"$target`"" >$null 2>&1
                                    }
                                }
                            }
                            if ($sync.OptHistory) {
                                foreach ($hFile in $historyFiles) {
                                    $hPath = Join-Path $bp.FullName $hFile
                                    if (Test-Path -LiteralPath $hPath) {
                                        Remove-Item -LiteralPath $hPath -Force -ErrorAction SilentlyContinue
                                    }
                                }
                            }
                        }
                    }

                    # Opera и Opera GX (кэш в Local, история в Roaming)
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
                                    if (Test-Path -LiteralPath $target) {
                                        cmd /c "rd /s /q `"$target`"" >$null 2>&1
                                    }
                                }
                            }
                        }

                        # Mozilla Firefox (только кэш, чтобы не повредить закладки в places.sqlite)
                        $ffRoot = Join-Path $profile.FullName 'AppData\Local\Mozilla\Firefox\Profiles'
                        if (Test-Path -LiteralPath $ffRoot) {
                            $ffProfiles = Get-ChildItem -LiteralPath $ffRoot -Directory -Force -ErrorAction SilentlyContinue
                            foreach ($ffp in $ffProfiles) {
                                foreach ($sub in $ffCacheSubDirs) {
                                    $target = Join-Path $ffp.FullName $sub
                                    if (Test-Path -LiteralPath $target) {
                                        cmd /c "rd /s /q `"$target`"" >$null 2>&1
                                    }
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
                                    if (Test-Path -LiteralPath $hPath) {
                                        Remove-Item -LiteralPath $hPath -Force -ErrorAction SilentlyContinue
                                    }
                                }
                            }
                        }
                    }
                }

                # 2b. Твики реестра профиля (деблоат и/или визуальные эффекты)
                if ($sync.OptProfiles -or $sync.OptVisuals) {
                    $ntuser = Join-Path $profile.FullName 'NTUSER.DAT'
                    if (Test-Path -LiteralPath $ntuser) {
                        $safeName       = $profile.Name -replace '[^a-zA-Z0-9]', '_'
                        $hiveName       = "TempHive_$safeName"
                        $loadedByScript = $false
                        $regRoot        = $null

                        $matchedCim = $cimProfiles | Where-Object { $_.LocalPath -eq $profile.FullName } | Select-Object -First 1
                        if ($matchedCim -and $matchedCim.SID -and (Test-Path -LiteralPath "Registry::HKEY_USERS\$($matchedCim.SID)")) {
                            $regRoot = "HKU\$($matchedCim.SID)"
                        } else {
                            reg load "HKU\$hiveName" "$ntuser" >$null 2>&1
                            if ($LASTEXITCODE -ne 0) {
                                Write-Log ([string]::Format((Get-Tr 'LogProfSkip'), $profile.Name))
                                $sync.ProfilesDone = $idx
                                $sync.Progress = 25 + [int](50 * ($idx / [math]::Max(1, $profiles.Count)))
                                continue
                            }
                            $regRoot = "HKU\$hiveName"
                            $loadedByScript = $true
                        }

                        $okCount       = 0
                        $expectedCount = 0
                        $runCleaned    = 0

                        if ($sync.OptProfiles) {
                            $expectedCount += 14

                            # Базовые настройки профиля (4)
                            if (Set-RegVal "$regRoot\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications" 'GlobalUserDisabled' '1') { $okCount++ }
                            if (Set-RegVal "$regRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'TaskbarDa' '0') { $okCount++ }
                            if (Set-RegVal "$regRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'ShowCopilotButton' '0') { $okCount++ }
                            if (Set-RegVal "$regRoot\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo" 'Enabled' '0') { $okCount++ }

                            # ContentDeliveryManager (9)
                            $cdm = "$regRoot\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager"
                            $cdmKeys = @(
                                'ContentDeliveryAllowed', 'OemPreInstalledAppsEnabled', 'PreInstalledAppsEnabled',
                                'PreInstalledAppsEverEnabled', 'SilentInstalledAppsEnabled', 'SubscribedContent-338388Enabled',
                                'SubscribedContent-338389Enabled', 'SubscribedContent-353698Enabled', 'SystemPaneSuggestionsEnabled'
                            )
                            foreach ($k in $cdmKeys) {
                                if (Set-RegVal $cdm $k '0') { $okCount++ }
                            }

                            # Классическое меню ПКМ Windows 11 (1) — без /d "" для PS 5.1
                            reg add "$regRoot\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32" /ve /t REG_SZ /f >$null 2>&1
                            if ($LASTEXITCODE -eq 0) { $okCount++ }

                            # Чистка автозагрузки OneDrive, Teams, Edge
                            $runKey     = "$regRoot\Software\Microsoft\Windows\CurrentVersion\Run"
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
                            $expectedCount += 8

                            # Упрощение анимаций и визуальных эффектов (8)
                            if (Set-RegVal "$regRoot\Control Panel\Desktop" 'DragFullWindows' '0' 'REG_SZ') { $okCount++ }
                            if (Set-RegVal "$regRoot\Control Panel\Desktop" 'MenuShowDelay' '200' 'REG_SZ') { $okCount++ }
                            if (Set-RegVal "$regRoot\Control Panel\Desktop\WindowMetrics" 'MinAnimate' '0' 'REG_SZ') { $okCount++ }
                            if (Set-RegVal "$regRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'ListviewAlphaSelect' '0') { $okCount++ }
                            if (Set-RegVal "$regRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'ListviewShadow' '0') { $okCount++ }
                            if (Set-RegVal "$regRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced" 'TaskbarAnimations' '0') { $okCount++ }
                            if (Set-RegVal "$regRoot\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects" 'VisualFXSetting' '3') { $okCount++ }
                            if (Set-RegVal "$regRoot\Software\Microsoft\Windows\DWM" 'EnableAeroPeek' '0') { $okCount++ }
                        }

                        Write-Log ([string]::Format((Get-Tr 'LogProfOk'), $profile.Name, $okCount, $expectedCount, $runCleaned))

                        if ($loadedByScript) {
                            [gc]::Collect()
                            [gc]::WaitForPendingFinalizers()
                            Start-Sleep -Milliseconds 300
                            reg unload "HKU\$hiveName" >$null 2>&1
                        }
                    }
                }

                $sync.ProfilesDone = $idx
                $sync.Progress = 25 + [int](50 * ($idx / [math]::Max(1, $profiles.Count)))
            }
            $sync.Step2 = 'done'
        } else {
            $sync.Step2    = 'skip'
            Write-Log (Get-Tr 'LogProfUserSkip')
            $sync.Progress = 75
        }

        # --- ЭТАП 3: Системная очистка диска ---
        if ($sync.OptSysClean) {
            $sync.Step3      = 'run'
            $sync.StatusKey  = 'StStep3'
            $sync.StatusArgs = @()

            Write-Log (Get-Tr 'LogRecycle')
            cmd /c "rd /s /q C:\`$Recycle.Bin" >$null 2>&1
            $sync.Progress = 82

            Write-Log (Get-Tr 'LogWU')
            sc.exe stop wuauserv >$null 2>&1
            sc.exe stop bits >$null 2>&1
            Start-Sleep -Seconds 3
            if (Test-Path 'C:\Windows\SoftwareDistribution\Download') {
                cmd /c "del /f /s /q `"C:\Windows\SoftwareDistribution\Download\*`" >nul 2>&1 & for /d %x in (`"C:\Windows\SoftwareDistribution\Download\*`") do @rd /s /q `"%x`" >nul 2>&1"
            }
            sc.exe start wuauserv >$null 2>&1
            sc.exe start bits >$null 2>&1
            $sync.Progress = 92

            Write-Log (Get-Tr 'LogDO')
            if (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue) {
                Delete-DeliveryOptimizationCache -Force -ErrorAction SilentlyContinue | Out-Null
            }
            $sync.Step3 = 'done'
        } else {
            $sync.Step3 = 'skip'
            Write-Log (Get-Tr 'LogSysSkip')
        }

        # Подсчёт освобождённого места
        $freeAfter  = (Get-PSDrive C -ErrorAction SilentlyContinue).Free
        $freedBytes = $freeAfter - $freeBefore
        if ($freedBytes -lt 0) { $freedBytes = 0 }
        $freedMB = [math]::Round(($freedBytes / 1MB), 1)
        $sync.FreedMB = $freedMB

        if ($freedMB -ge 1024) {
            $freedFormatted = "$([math]::Round(($freedMB / 1024), 2)) $(Get-Tr 'UnitGB')"
        } else {
            $freedFormatted = "$freedMB $(Get-Tr 'UnitMB')"
        }

        $sync.Progress = 100
        Write-Log ([string]::Format((Get-Tr 'LogDone'), $freedFormatted))
    }
    catch {
        Write-Log "[ERROR] $($_.Exception.Message)"
    }
    finally {
        $sync.IsRunning  = $false
        $sync.IsFinished = $true
    }
}

# Таймер опроса фонового потока (150 мс)
$pollTimer = New-Object System.Windows.Threading.DispatcherTimer
$pollTimer.Interval = [TimeSpan]::FromMilliseconds(150)

# Таймер обратного отсчёта выключения (20 сек)
$shutTimer = New-Object System.Windows.Threading.DispatcherTimer
$shutTimer.Interval = [TimeSpan]::FromSeconds(1)

# Таймер возврата надписи на кнопке копирования лога
$copyTimer = New-Object System.Windows.Threading.DispatcherTimer
$copyTimer.Interval = [TimeSpan]::FromMilliseconds(1600)
$copyTimer.Add_Tick({
    $copyTimer.Stop()
    $btnCopyLog.Content = $L[$sync.Lang].BtnCopyLog
})

function Start-Workflow {
    if ($sync.IsRunning -or $sync.IsFinished) { return }

    $anyTask = ([bool]$chkRestore.IsChecked -or [bool]$chkWinUtil.IsChecked -or [bool]$chkHiber.IsChecked -or
                [bool]$chkProfiles.IsChecked -or [bool]$chkVisuals.IsChecked -or [bool]$chkBrowsers.IsChecked -or
                [bool]$chkHistory.IsChecked -or [bool]$chkSysClean.IsChecked -or [bool]$chkShutdown.IsChecked)
    if (-not $anyTask) {
        $sync.StatusKey  = 'StNoOpt'
        $sync.StatusArgs = @()
        Update-DynamicLabels
        return
    }

    $sync.OptRestore  = [bool]$chkRestore.IsChecked
    $sync.OptWinUtil  = [bool]$chkWinUtil.IsChecked
    $sync.OptHiber    = [bool]$chkHiber.IsChecked
    $sync.OptProfiles = [bool]$chkProfiles.IsChecked
    $sync.OptVisuals  = [bool]$chkVisuals.IsChecked
    $sync.OptBrowsers = [bool]$chkBrowsers.IsChecked
    $sync.OptHistory  = [bool]$chkHistory.IsChecked
    $sync.OptSysClean = [bool]$chkSysClean.IsChecked
    $sync.OptShutdown = [bool]$chkShutdown.IsChecked
    $sync.IsRunning   = $true

    foreach ($c in $allCheckboxes) { $c.IsEnabled = $false }
    foreach ($p in $allPresets)    { $p.IsEnabled = $false }
    $btnStart.IsEnabled = $false
    $btnStart.Content   = $L[$sync.Lang].BtnRunning

    $script:workerPs = [powershell]::Create()
    $null = $script:workerPs.AddScript($workerScript).AddArgument($sync)
    $script:workerHandle = $script:workerPs.BeginInvoke()
    $pollTimer.Start()
}

$pollTimer.Add_Tick({
    $msg = $null
    $appended = $false
    while ($sync.LogQueue.TryDequeue([ref]$msg)) {
        $txtLog.AppendText("$msg`r`n")
        $appended = $true
    }
    if ($appended) { $txtLog.ScrollToEnd() }

    $prgMain.Value = $sync.Progress
    Update-DynamicLabels

    if ($sync.IsFinished) {
        $pollTimer.Stop()
        if ($script:workerPs) {
            try { $script:workerPs.EndInvoke($script:workerHandle) } catch {}
            $script:workerPs.Dispose()
            $script:workerPs = $null
        }

        $prgMain.Foreground = $brushes.DoneBd
        $btnStart.Content   = $L[$sync.Lang].BtnFinished

        if ($sync.OptShutdown) {
            $script:shutActive  = $true
            $script:shutSeconds = 20
            $sync.Step4         = 'run'
            $sync.StatusKey     = 'StDoneShut'
            $sync.StatusArgs    = @(20)
            $btnClose.Visibility      = 'Collapsed'
            $btnCancelShut.Content    = [string]::Format($L[$sync.Lang].BtnCancelShut, 20)
            $btnCancelShut.Visibility = 'Visible'
            Update-DynamicLabels
            shutdown /s /t 20 /c "WinUtil and profile tweaks finished. Shutting down in 20 seconds..."
            $shutTimer.Start()
        } else {
            $sync.Step4      = 'skip'
            $sync.StatusKey  = 'StDoneStay'
            $sync.StatusArgs = @()
            Update-DynamicLabels
        }
    }
})

$shutTimer.Add_Tick({
    $script:shutSeconds--
    if ($script:shutSeconds -le 3 -and -not $script:cleanupTriggered) {
        Invoke-SelfCleanup
    }
    if ($script:shutSeconds -le 0) {
        $shutTimer.Stop()
        $btnCancelShut.IsEnabled = $false
        $sync.Step4      = 'done'
        $sync.StatusKey  = 'StShutNow'
        $sync.StatusArgs = @()
        Update-DynamicLabels
    } else {
        $sync.StatusKey  = 'StDoneShut'
        $sync.StatusArgs = @($script:shutSeconds)
        $btnCancelShut.Content = [string]::Format($L[$sync.Lang].BtnCancelShut, $script:shutSeconds)
        Update-DynamicLabels
    }
})

$btnLangRU.Add_Click({ Apply-Language 'RU' })
$btnLangEN.Add_Click({ Apply-Language 'EN' })

$btnPresetSafe.Add_Click({ Apply-Preset 'safe' })
$btnPresetFull.Add_Click({ Apply-Preset 'full' })
$btnPresetClean.Add_Click({ Apply-Preset 'clean' })

$btnStart.Add_Click({ Start-Workflow })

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
    if (-not $txtLog.Text) { return }
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter   = 'Text files (*.txt)|*.txt|Log files (*.log)|*.log|All files (*.*)|*.*'
    $dlg.FileName = "WinUtil_Optimizer_v${appVersion}_$((Get-Date).ToString('yyyyMMdd_HHmmss')).txt"
    if ($dlg.ShowDialog() -eq $true) {
        try {
            [System.IO.File]::WriteAllText($dlg.FileName, $txtLog.Text, [System.Text.UTF8Encoding]::new($true))
            $sync.StatusKey  = 'StLogSaved'
            $sync.StatusArgs = @([System.IO.Path]::GetFileName($dlg.FileName))
            Update-DynamicLabels
        } catch {}
    }
})

$btnCancelShut.Add_Click({
    if ($script:shutActive) {
        $shutTimer.Stop()
        $script:shutActive = $false
        shutdown /a >$null 2>&1
        $sync.Step4      = 'cancel'
        $sync.StatusKey  = 'StShutCancel'
        $sync.StatusArgs = @()
        Update-DynamicLabels
        $txtLog.AppendText("[$((Get-Date).ToString('HH:mm:ss'))] $($L[$sync.Lang].LogShutCancel)`r`n")
        $txtLog.ScrollToEnd()
        $btnCancelShut.Visibility = 'Collapsed'
        $btnClose.Visibility      = 'Visible'
    }
})

$btnClose.Add_Click({ $window.Close() })

$window.Add_Closed({
    $pollTimer.Stop()
    $shutTimer.Stop()
    $copyTimer.Stop()
    if ($sync.ActiveProc -and -not $sync.ActiveProc.HasExited) {
        try { $sync.ActiveProc.Kill() } catch {}
    }
    if ($script:workerPs) {
        try { $script:workerPs.Stop(); $script:workerPs.Dispose() } catch {}
    }
    Invoke-SelfCleanup
})

Apply-Language $initialLang
$null = $window.ShowDialog()