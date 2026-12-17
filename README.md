# TV Remote (iOS)

Свой пульт для Android TV / Google TV по протоколу Android TV Remote v2.
Без рекламы и подписок. Гибридный интерфейс: тачпад + кнопки.

## Сборка на Windows

1. Загрузите проект в **приватный** репозиторий GitHub.
2. Вкладка Actions -> iOS Build -> Run workflow (файл `.github/workflows/ios.yml`).
3. Скачайте артефакт `TVRemote-unsigned` -> распакуйте -> получите `TVRemote-unsigned.ipa`.
4. На Windows: iTunes и iCloud **с сайта Apple** (не из Microsoft Store!), затем Sideloadly.
5. Sideloadly: перетащить .ipa, ввести Apple ID, Start.
6. На iPhone: Настройки -> Основные -> VPN и управление устройством -> Доверять.
   На iOS 16+: включить Режим разработчика.

## Использование

1. Запустите приложение, разрешите доступ к локальной сети.
2. Выберите ТВ в списке.
3. Введите код с экрана телевизора (шестнадцатеричный, 6 символов).
4. Пульт готов: свайп — навигация, тап — OK, кнопки внизу.

## Технические детали

- Порт 6467 — сопряжение, порт 6466 — управление (TLS, protobuf).
- Формат сообщений: 4 байта длины (big-endian) + protobuf.
- RemoteMessage (remotemessage.proto):
  - поле 1  — RemoteConfigure (init),
  - поле 8  — RemotePingRequest (отвечаем полем 9),
  - поле 10 — RemoteKeyInject { key_code, direction } (direction: 1 START_LONG, 2 END_LONG, 3 SHORT),
  - поле 21 — RemoteImeBatchEdit (ввод текста),
  - поле 90 — RemoteAppLinkLaunchRequest (запуск приложений).
- PairingMessage (pairingmessage.proto):
  - поле 1 — protocol_version (2), поле 2 — status (STATUS_OK = 200),
  - поля 10/14/12/40 — request / option / configuration / secret,
  - код PIN передаётся как hex-байты в SHA-256:
    SHA256(client_modulus + client_exponent + server_modulus + server_exponent + pin_bytes).
- Протокол v2 работает при версии Android TV Remote Service >= 5.

## Отладка

- Симулятор не увидит ТВ — только реальный iPhone.
- Если сопряжение не проходит: проверьте, что введённый код и код на ТВ совпадают;
  если ошибка STATUS_BAD_SECRET — порядок модулей/экспонент можно поменять в Pairing.swift.
- Ввод текста: поле ввода на ТВ должно быть в фокусе.
