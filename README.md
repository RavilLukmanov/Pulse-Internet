# Pulse Internet

[English below](#english) · [Пилот на Mac](Beta-RU.txt) · [Пилот на Windows](windows/README-RU.txt)

**Интернет пропадает на несколько минут?** Pulse сохраняет время сбоев и помогает понять, что проверить первым. Интерфейс на русском. Это бета для сборки из исходников.

### Первый запуск

На Mac откройте Pulse Internet.app и нажмите **Демо**. Кнопка **Выйти из демо** вернёт вашу историю без сетевых запросов. **Начать** включает наблюдение, **Пауза** останавливает новые проверки. На Windows запустите EXE с параметром `--demo` для примера без сети или подтвердите наблюдение при обычном запуске. Закройте окно для остановки.

Синтетический пример для Mac

| Время | Что видно | Возможное объяснение |
|---|---|---|
| 10:00 | HTTPS 2/2 | Оба сайта доступны |
| 10:01–10:03 | Роутер отвечает, DNS 2/2, HTTPS 0/2 | Возможно, сбой провайдера или фильтрация |
| 10:04 | HTTPS 2/2 | Связь восстановлена |

Интервал показывает наблюдения. Точные границы сбоя неизвестны. Пропуск после сна или паузы не доказывает обрыв. Роутер может блокировать ping. Признаки VPN косвенные. Скорость и уровень сигнала не измеряются.

### Приватность и ограничения

По умолчанию через минуту после завершения проверки повторяются поиск адресов и HTTPS HEAD к example.com и www.apple.com, а при возможности один ping шлюза. Сайты видят адрес выхода, DNS-запросы доступны используемому резолверу. Нет сервера приложения, телеметрии или изменения маршрутов. Отчёт содержит время и результаты без IP и названий сетей. Проверьте его перед копированием.

История на диске без дополнительного шифрования. Для удаления закройте приложение и удалите соответствующий файл из таблицы ниже. Mac использует локальную подпись ad hoc без нотариального заверения. Windows EXE без подписи, работа на реальном ПК не проверена. Не отключайте защиту системы.

## English

Pulse Internet is a Russian-language desktop beta for intermittent connectivity problems. It records when checks fail and recover. Build from source using the commands below. On Mac, **Демо** opens a synthetic two-minute incident and **Выйти из демо** restores the previous timeline offline. **Начать** starts monitoring and **Пауза** pauses it. Windows offers an offline `--demo` example. Confirm the normal launch to monitor, then close the window to stop.

By default, each completed check is followed by a 60-second wait. Pulse resolves example.com and www.apple.com, sends HTTPS HEAD requests and may ping the local gateway once. The sites see your exit address and the resolver can see DNS queries. No app backend, telemetry or route changes. A missing ping reply, a tunnel signal or a failed website cannot establish fault. Sampling can miss brief outages. Gaps are marked separately. No bandwidth measurement.

History and reports contain times and diagnostic results without IP addresses or network names. Review before sharing. To clear history, quit and remove the local file. No app-level encryption.

| Platform | Local storage | Status |
|---|---|---|
| macOS 13+ Apple Silicon | `~/Library/Application Support/local.pulseinternet.beta/events.json` · 200 events | Local ad hoc signature, no notarization |
| Windows 10/11 x64 | `%LOCALAPPDATA%\PulseInternetBeta\checks.json` · 100 events | Unsigned, Windows runtime unverified |

### Сборка и тесты / Build and test

Mac · Apple Command Line Tools with Swift and macOS SDK, from repository root

```sh
sh build.sh
"dist/Pulse Internet.app/Contents/MacOS/PulseInternet" --isolated --test
open "dist/Pulse Internet.app"
```

Windows · PowerShell, Go 1.25+ x64, standard library only

```powershell
cd windows
go test -v ./...
go vet ./...
go build -trimpath -buildvcs=false -ldflags="-H windowsgui -s -w" -o Pulse-Windows-x64.exe .
.\Pulse-Windows-x64.exe --demo
```

Windows uses built-in PowerShell for optional gateway and VPN observations. It has a fixed interval and a compact text view. CI builds both targets and exercises synthetic cases. It does not certify GUI behavior or real network conditions.

[MIT](LICENSE) covers the original code and documentation in this repository.
