# Anixart iOS

Нативное приложение Anixart для iPhone (Swift + SwiftUI) со встроенным плеером AnixPlayer (mpv + FFmpeg, Anime4K на Metal).

Проект создаётся с нуля по материалам анализа APK `anixart_v11-3.apk` и `AnixPlayer 1.4.apk` (JADX, ресурсы, Retrofit-интерфейсы, манифесты).

## Правила проекта

- Только нативные iOS-технологии: SwiftUI, UIKit, URLSession, AVFoundation, Metal, SwiftData, Keychain.
- Никакого WebView как основы, никаких заглушек, фиктивных кнопок и выдуманных API.
- Оригинальные ресурсы Anixart переносятся в `Assets.xcassets`; библиотечные ресурсы Android-библиотек не переносятся.
- `AVPlayer` — резервный движок; основной — `MPVPlaybackEngine` (libmpv/FFmpeg, XCFramework из Releases).
- Android `.so` не используются.

## Структура

```
AnixartIOS/        исходники приложения
Assets/            оригинальные ресурсы (Assets.xcassets)
Docs/              план, карта экранов, API, ресурсы, отчёты
Tools/             скрипты извлечения ресурсов и проверок
.github/workflows/ сборка iOS (Simulator + unsigned IPA)
```

## Статус

Этап 1: инвентаризация материалов и каркас репозитория. См. `Docs/PLAN.md`.
