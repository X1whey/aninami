# Aninami (iOS)

Aninami — нативное приложение для iPhone: каталог аниме и встроенный плеер. Работает с API Anixart.

Раньше проект назывался Anixart iOS. Теперь это отдельное приложение Aninami на API Anixart, без притязаний быть его прототипом.

## API

Все ручки взяты из проверенного рабочего веба [X1whey/anixart-web](https://github.com/X1whey/anixart-web) (`js/app.js` и страница проверки `check/`):

- каталог: `POST filter/{page}` с `{sort}` (1 популярное, 3 рейтинг, 4 новинки, 5 обновления);
- поиск: `POST search/releases/{page}` с `{query}` -> `content`;
- релиз: `GET release/{id}` -> `release`;
- озвучки, источники, серии: `episode/{rid}`, `episode/{rid}/{tid}`, `episode/{rid}/{tid}/{sid}`;
- видео: `episode/target/{rid}/{sid}/{pos}` -> `episode` (у Kodik ссылка без query);
- избранное: `GET favorite/all/{page}`, `POST favorite/add` и `favorite/remove` с `{release_id}`;
- вход: `POST auth/signIn` form-urlencoded `{login, password}` -> `profileToken.token`;
- регистрация: `POST auth/signUp` form-urlencoded `{login, email, password}` с заголовком `X-Long-Code: 1` -> `hash`; `POST auth/verify` `{login, email, password, hash, code}` -> токен; `POST auth/resend` тем же набором; `POST auth/checkLogin` `{login}` -> `available`, `suggestedLogins`;
- профиль: `GET profile/info` -> `profile` или объект в корне;
- постеры: `s.anixmirai.com/posters/{image}.jpg` через прокси `images.weserv.nl`.

Токен передаётся query-параметром `token`. При ответе 401 сессия сбрасывается.

## Сборка

GitHub Actions собирает приложение на macOS 15 с Xcode 26.x, публикует `Aninami.ipa` в Releases и обновляет `apps.json` для LiveContainer.

Источник для LiveContainer: `https://raw.githubusercontent.com/X1whey/aninami/main/apps.json`.

## Структура

```
AnixartIOS/        исходники приложения (SwiftUI)
Tools/             генератор Xcode-проекта и обновление apps.json
.github/workflows/ сборка iOS (Simulator + unsigned IPA, релиз, apps.json)
```
