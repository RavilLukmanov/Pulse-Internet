# Diagnostic contract / Правила диагностики

Both native tests consume [cases.json](windows/cases.json). Each row is
`[[gateway, DNS successes, HTTPS successes, tunnel signal], expected]`.
Booleans may be null (unavailable). Counts range from zero to two.
Apply the first matching rule. These are observations and hypotheses, never attribution.

| Condition | Code | Смысл |
|---|---|---|
| HTTPS = 2 | ok | Оба ресурса ответили, даже если ping заблокирован |
| HTTPS = 1 | partial | Один ресурс недоступен |
| Gateway = false | lan | Шлюз не ответил, возможна фильтрация |
| DNS = 0 | dns | Нет адресов, возможен общий обрыв |
| Gateway or tunnel signal unknown | unknown | Мало данных для локализации |
| Tunnel signal true | vpn | Проверить туннель и внешнюю связь |
| Otherwise | wan | Проверить внешнюю связь и фильтрацию |

A negative VPN signal cannot rule out third-party tunnels. DNS may be cached.
