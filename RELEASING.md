# Инструкция по выпуску новых версий NewPunto

Этот документ описывает полный процесс подготовки, сборки и публикации нового релиза **NewPunto** (включая обновление манифеста `releases/latest.json`, чтобы установленные копии программы на других Mac сами подкачали обновление).

---

## 1. Подготовка изменений и тестирование

Перейдите в папку проекта:

```bash
cd "/Users/olegantipchuk/Downloads/new punto"
```

После внесения изменений в код обязательно прогоните встроенные тесты ядра (`PuntoCore`):

```bash
swift run PuntoCoreTestRunner
```

Убедитесь, что все проверки прошли (`0 failed`).

---

## 2. Поднятие номера версии и сборки

Откройте файл [Resources/Info.plist](Resources/Info.plist) и обновите два поля:

```xml
<key>CFBundleShortVersionString</key>
<string>1.1.1</string>
<key>CFBundleVersion</key>
<string>5</string>
```

Правила версионирования:
- `CFBundleShortVersionString` — видимая версия для пользователей (`1.1.0` → `1.1.1` для исправлений, `1.2.0` для новых функций).
- `CFBundleVersion` — целое число сборки (`4` → `5`, `6`, `7`...), которое **всегда должно расти** с каждым выпуском.
- `NewPuntoBuildDate` вручную менять не нужно — скрипт сборки автоматически подставит текущее время в UTC (`ISO-8601`).

*(Опционально)* Обновите описание изменений для окна автообновления в поле `"notes"` внутри [scripts/build_installer.sh](scripts/build_installer.sh), а также ссылку в [releases/README.md](releases/README.md), если нужно.

---

## 3. Сборка универсальных установщиков и обновление `releases/`

Запустите скрипт релизной сборки:

```bash
./scripts/build_installer.sh
```

Что сделает скрипт автоматически:
1. Скомпилирует универсальный релизный бинарник (`arm64` Apple Silicon + `x86_64` Intel).
2. Проставит актуальную дату и время сборки (`NewPuntoBuildDate`) в `Info.plist`.
3. Соберёт `NewPunto-<версия>.dmg` и `NewPunto-<версия>.pkg`.
4. Удалит предыдущие версии `.dmg`/`.pkg` из папки `releases/` и скопирует туда новые.
5. Посчитает `SHA-256` контрольные суммы и перезапишет `releases/latest.json`.
6. Удалит промежуточный `build/NewPunto.app` и уберёт его из LaunchServices, чтобы на вашем Mac не оставалось дубликатов.

Проверьте содержимое `releases/latest.json`:

```bash
cat releases/latest.json
```

---

## 4. Публикация релиза в репозиторий GitHub

Зафиксируйте изменения и отправьте в ветку `main`:

```bash
git status
git add -A
git commit -m "Release NewPunto 1.1.1"
git push origin main
```

После `git push`:
- В течение **7 дней** (или сразу при нажатии **«Проверить обновления…»**) все установленные копии **NewPunto** увидят новую версию в `releases/latest.json`, сами скачают `.pkg`, проверят `SHA-256` и предложат нажать **«Установить сейчас»**.

---

## 5. Обновление на текущем компьютере (если ставите сразу себе)

Чтобы поставить только что собранный `.pkg` на свой Mac:

```bash
open releases/NewPunto-*.pkg
```

Или проверьте прямо из работающего приложения: **значок `[⇄]` вверху экрана → «Проверить обновления…»**.

> **Важно (пока без платного сертификата Apple Developer ID):**
> После установки новой версии поверх `/Applications/NewPunto.app` macOS сбросит «Универсальный доступ» из-за изменившегося хэша локальной подписи. Чтобы быстро обновить доступ на своём Mac:
> ```bash
> killall NewPunto 2>/dev/null; tccutil reset Accessibility com.newpunto.app && sleep 1 && open /Applications/NewPunto.app
> ```

---

## 6. Переход на официальную подпись Apple Developer ID (на будущее)

Когда у вас появится сертификат **Developer ID Application** и **Developer ID Installer** (`$99/год` в Apple Developer Program):

1. В [scripts/build_app.sh](scripts/build_app.sh) замените локальную подпись:
   ```bash
   codesign --force --deep --options runtime --timestamp --sign "Developer ID Application: Ваше Имя (TEAMID)" "$APP_BUNDLE"
   ```
2. В [scripts/build_installer.sh](scripts/build_installer.sh) подпишите `.pkg`:
   ```bash
   pkgbuild ... --sign "Developer ID Installer: Ваше Имя (TEAMID)" "$PKG_PATH"
   ```
3. Отправьте `.dmg` и `.pkg` на нотаризацию Apple (`xcrun notarytool submit ... --wait`) и прикрепите билет (`xcrun stapler staple ...`).

После этого обновления перестанут сбрасывать «Универсальный доступ», а чужие Mac будут открывать установщики без предупреждений Gatekeeper.
