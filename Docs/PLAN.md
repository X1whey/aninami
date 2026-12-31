# Полный перенос Anixart + AnixPlayer на iOS (новый проект, с нуля)

## Решения (Nimiksik, 2026-12-31)
- Репозиторий: `X1whey/anixart`.
- База: с нуля. `AnixartIOS_GitHub_Repository_v77.zip` — справочный материал, не копируем.
- mpv/FFmpeg: собирать в GitHub Actions, XCFramework хранить в Releases.
- Anime4K: Metal-версия всех шейдеров и моделей, но пока БЕЗ оптимизаций (память/нагрев/шаг обработки).
- Сначала анализ и план; изменения и новое — только с его ведома.

## Материалы (изучено 2026-12-31)
Dropbox `/Anixart ios/Anixart_Source_Pack_RU`:
- `anixart_v11-3.apk` (20 740 822 Б), `AnixPlayer 1.4.apk` (36 900 830 Б), `jadx-1.5.7.zip`.
- `Anixart_iOS_Unified_Technical_Spec.md` (171 881 Б, этапы A–G + части I–II).
- `ANIXART_FUNCTIONAL_MAP.md`, `AnixPlayer_1-4_technical_analysis.md`, `architecture_notes.md`, `app_classes.md`, `PROMPT_FOR_AI_RU.md`, `START_HERE_RU.md`.
- `Anixart_v11-3_complete_analysis_v4.zip`: `anixart_v11-3_jadx/` (25 028 java, 3 931 файл res: 2 609 xml, 923 png, 46 webp, 29 glsl, 17 json, 15 mp3, 4 ttf, 2 otf; static_analysis), `API_ENDPOINT_INVENTORY.md`, `SCREEN_RECONSTRUCTION_MATRIX.md`, `RESOURCE_INVENTORY.md`, `PLAYER_TECHNICAL_SPEC.md`, `MANIFEST_COMPONENTS.md`.
- `AnixartIOS_GitHub_Repository_v77.zip`: v77 iOS-проект (20 Swift-файлов, Docs V1–V77, Tools). Справочно.

## Ключевые факты
- API: base `https://api-s.anixsekai.com/`, `User-Agent: Anixart/11.0`, `API-Version: v2`.
- AnixPlayer: mpv + FFmpeg (libmpv, libav*, mediainfo, zen), декодер Auto/SW/HW/HW+, Crop/Fit/Stretch, повторы OFF/ONE/ALL, PiP, MediaPlaybackService, Anime4K manager (+14 GLSL), Room, жесты.
- Ресурсы Anixart: собственные drawable/mipmap/шрифты/raw (mp3, glsl, json) + много библиотечных (abc_, mtrl_, m3_, monetization_, exo_, media3_) — их не переносим.

## Этапы
1. Инвентаризация материалов и каркас репозитория. [в работе]
2. Карта экранов и API.
3. Извлечение оригинальных ресурсов Anixart → Assets.xcassets + таблица Android→iOS.
4. Анализ AnixPlayer → спека плеера.
5. Архитектура iOS (SwiftUI, URLSession, Keychain, SwiftData, AVPlayer + MPVPlaybackEngine).
6. Экраны Anixart: главная, каталог, поиск, фильтры, страница аниме, серии/источники, коллекция, история, профиль, авторизация/регистрация, настройки, уведомления и остальные найденные.
7. API-слой (реальные ручки, snake_case DTO, токен в Keychain).
8. Плеер AnixPlayer (встроенный, все функции).
9. mpv + FFmpeg XCFramework в Actions (arm64 + simulator arm64), мост ObjC/Swift, MPVPlaybackEngine; AVPlayer — резерв.
10. Anime4K на Metal: все 14 шейдеров и модели Restore/Upscale/Denoise CNN, режимы; без оптимизаций пока.
11. Тесты, сборка Actions, релизный ipa, документация.
