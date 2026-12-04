# Camp Z: Last Night 3D

Проект использует Godot 4.7.2 Standard, GDScript и рендерер Compatibility. Откройте `project.godot` в редакторе и нажмите F5.

## В браузере

### Open Server Panel

Откройте [Camp Z в Open Server](https://camp-z.local/). Настройки домена лежат в `.osp/project.ini` в корне репозитория. Публичная папка — `godot/build/web`. При первом подключении проекта перезапустите Open Server Panel, чтобы он перечитал конфигурацию домена.

Установите экспортные шаблоны той же версии Godot. Запустите следующие команды из папки `godot`.

Новая версия для `camp-z.local` собирается одной командой: импорт ресурсов, экспорт Web, упаковка и правила кэша.

```powershell
python tools/build_web.py
```

Скрипт берёт Godot из переменной `GODOT`, затем из `build/toolchain`, затем из `PATH`. Внутри он выполняет то же, что и ручные шаги:

```powershell
godot --headless --path . --export-release Web build/web/index.html
python tools/pack_web.py build/web/index.html --open-server --archive build/Camp-Z-Web.zip
```

Упаковщик на Python 3.11+ добавляет сжатый `index.wasm.gz`. Флаг `--open-server` копирует `.osp/web.htaccess`: перенаправление с HTTP на HTTPS и заголовки кэша.

Кэширование устроено так:

- `index.js`, `index.pck` и `index.wasm.gz` запрашиваются с хешем содержимого (`?v=…`). Сервер отдаёт их с `immutable` на год, а страница дополнительно хранит большие файлы в Cache Storage и удаляет файлы прошлых сборок. Повторный запуск ничего не скачивает, кроме `version.json`.
- `index.html` и остальные файлы без хеша перепроверяются при каждом запросе (`no-cache`).
- `version.json` хранит ревизию сборки и не кэшируется. Если при запуске ревизия страницы устарела, страница перезагружается один раз. Во время игры проверка идёт каждые 5 минут и при возврате на вкладку, а при выходе новой версии появляется кнопка «Обновить».

На GitHub Pages заголовки задать нельзя, но хеши в адресах, Cache Storage и `version.json` работают так же.

Для разовой проверки по localhost можно выполнить `python -m http.server 8000 --bind 127.0.0.1 --directory build/web` и открыть [игру на localhost](http://127.0.0.1:8000/).

### GitHub Pages

Когда будете готовы опубликовать игру, выберите **GitHub Actions** в настройках репозитория **Settings → Pages → Build and deployment → Source**. Отправьте проект и `.github/workflows/pages.yml` в ветку `main`. Workflow сам установит Godot, соберёт и сожмёт веб-версию, затем опубликует её. После настройки его также можно запустить вручную из **Actions → Camp Z on GitHub Pages**.

Ожидаемый адрес — [dreamerview.github.io/camp-z/](https://dreamerview.github.io/camp-z/). GitHub Actions публикует только результат экспорта. Ресурсы загружаются по относительным адресам, поэтому сборка работает в подпапке `/camp-z/`.

Настольные профили Windows, Linux и macOS используют соответствующие экспортные шаблоны. Для запуска файла Linux может потребоваться `chmod +x Camp-Z.x86_64`. Профиль Android использует JDK и Android SDK и поддерживает отладочный APK для ARM64. Для сборки и подписи нативного приложения iOS нужны macOS, Xcode и команда Apple Developer.

## Управление

| Действие | Клавиши |
| --- | --- |
| Свободное движение | WASD или стрелки, относительно камеры |
| Вращение камеры | Мышь |
| Бег и прыжок | Shift и Пробел |
| Прицел из-за плеча и огонь | ПКМ и ЛКМ |
| Перезарядка / автоогонь | R / Q |
| Стройка | B, затем 1–4 и ЛКМ по отмеченной клетке |
| Ремонт и улучшение | E рядом с постройкой |
| Улучшение лагеря и найм | F или ↑ на крестовине у костра внутри лагеря, также кнопка «База +1» |
| Броня и оружие | в меню стройки: 5 броня, 6 пистолет, 7 дробовик, 8 M4, 9 АК-47, 0 M14 (покупка) |
| Смена оружия | 1 пистолет, 2 дробовик, 3 M4, 4 АК-47, 5 M14 (вне меню стройки, если куплено) |
| Начать ночь / пауза | N / P или Esc |
| Переключить захват курсора | Tab |

На сенсорном экране стик отвечает за движение и бег при полном отклонении. Свайп по сцене поворачивает камеру. Кнопки позволяют стрелять, прыгать, перезаряжаться и строить. Геймпад поддерживает движение левым стиком, камеру правым, бег нажатием левого стика, стрельбу правым триггером, прыжок кнопкой A, перезарядку кнопкой X, взаимодействие кнопкой Y и паузу кнопкой Start.

## База и отряд

Первый забег начинается с лагеря первого уровня и одного следопыта. Золото повышает уровень лагеря до четвёртого (см. «Развитие лагеря»). Каждое улучшение добавляет прочность и заменяет модель лагеря. Уровни 2 и 3 нанимают по бойцу, поэтому в отряде не больше трёх (`Rules.SQUAD_MAX`): следопыт, штурмовик и защитник. Четвёртый уровень даёт только прочность. Следопыт быстро сближается, штурмовик идёт в лоб, а защитник держится вплотную. Бойцы преследуют замеченного заражённого и возвращаются к герою после боя.

У каждого бойца своя модель: `follower_1.glb` (следопыт), `follower_2.glb` (штурмовик) и `follower_3.glb` (защитник, 1,70 м). Исходники `follow-1..3.fbx` лежат в `tools/characters/follower_N.fbx`. Они были в A-позе и переведены в T-позу. Модели упрощены для толпы до 15 000 треугольников, текстура 1024 px. Все бойцы носят пистолет и играют пистолетный пак героя (`CrowdAnimator`, профиль `shooter`).

У каждого бойца есть здоровье и броня (`hp`, `armor` в `Rules.FIGHTERS`). Зомби идут на ближайшего из героя и бойцов и бьют того, кто рядом. Броня принимает урон первой. На нуле боец выбывает и через `FIGHTER_RESPAWN` (15 с) возвращается в строй полностью целым.

## Развитие лагеря

Лагерь — один улучшаемый объект. Игрок не расставляет его стены и здания: при улучшении модель лагеря целиком заменяется моделью следующего уровня. Свои постройки (стены, калитки, турели, медпосты) по-прежнему можно ставить вокруг лагеря.

| Уровень | Название | Стоимость | Прочность | Модель |
|---|---|---|---|---|
| 1 | Временный лагерь | — | 380 | `tools/camps/level-1.glb` |
| 2 | Укреплённый лагерь | 60 | 520 | `tools/camps/level-2.glb` |
| 3 | Деревянная база | 95 | 700 | `tools/camps/level-3.glb` |
| 4 | Металлическая база | 140 | 920 | `tools/camps/level-4.glb` |

На четвёртом уровне улучшение недоступно («Макс. уровень»). При улучшении лагерь сохраняет полученный урон: прибавляется только разница максимумов.

### Устройство

- **Конфигурация** — `assets/camp/camp_levels.tres` (`CampConfig`, строки `CampLevelSpec`). Для каждого уровня в ней хранятся название, путь к сцене, стоимость перехода на уровень, прочность и признак найма бойца. Код не знает, сколько уровней: максимум — это последняя строка.
- **Сцена уровня** — `assets/camp/level_N.tscn` (`CampLevel`):
  - `Model` — оптимизированная GLB;
  - `Spawns/Spawn1..8` (`Marker3D`) — точки появления;
  - `Interact` (`Marker3D`) у костра — здесь нажимают F;
  - `FireLight` — свет костра, его ночное свечение ведёт `world.gd`;
  - в свойствах сцены: площадка лагеря (`footprint`), коробки препятствий (`boxes`) и проём (`gate`).
- **Коллизии и навигация** берутся из этих коробок: столкновения героя и бойцов (`resolve_ground_actor`), сетка путей отряда (`AStarGrid2D` в `squad.gd`), перекрытие выстрелов и камеры (`obstacle_hit`). Для зомби вся площадка твёрдая: они не заходят внутрь, а касание края — это удар по лагерю. Поэтому внутри лагеря безопасно, а выйти можно через проём. Сеток `NavigationRegion3D` в проекте нет: отряд всегда ходил по своей сетке, теперь в неё добавлены коробки уровня.
- **`CampAuthority`** (`scripts/camp/camp_authority.gd`) — хозяин состояния комнаты, без узлов сцены. Он хранит уровень, проверяет запрос (рядом с костром, жив, хватает золота, не идёт другой переход), списывает золото, назначает каждому живому игроку свою точку появления, ждёт готовности всех клиентов и при ошибке возвращает золото. Все решения он отдаёт сигналами со словарями из простых значений (`upgrade_started` / `upgrade_finished` / `upgrade_failed`), а `snapshot()` отдаёт уровень подключившемуся позже.
- **`CampSite`** (`scripts/camp/camp_site.gd`) — клиентская часть. Держит в сцене только текущий уровень, следующий загружает заранее (в память, не в сцену) и проигрывает переход.

### Переход между уровнями

1. Управление блокируется, бой в комнате приостанавливается: враги, выстрелы, турели, отряд, таймер ночи и появление врагов стоят, урон не проходит.
2. Экран за 0,5 с темнеет до чёрного (`CanvasLayer` 100 поверх интерфейса).
3. На чёрном экране новый уровень заменяет старый. Старый отсоединяется, но хранится до подтверждения комнаты. Постройки, попавшие на новую площадку, возвращаются с возвратом цены, враги выталкиваются за край, летящие выстрелы удаляются. Сетка путей перестраивается.
4. Герой и живые бойцы встают на свои точки: скорость и прыжок сброшены, камера переставлена сразу. Здоровье, оружие, патроны и броня не меняются. Бойцы без сознания не воскрешаются и не переносятся.
5. Несколько кадров новый лагерь рисуется под чёрным экраном (компиляция шейдеров), пока загружается уровень после него. Потом клиент сообщает комнате о готовности и ждёт `upgrade_finished`.
6. Применяются прочность и найм бойца, экран светлеет за 0,7 с, появляется «Лагерь улучшен! Уровень N», управление возвращается.

Если сцену нового уровня не удалось загрузить, комната возвращает золото, старый лагерь остаётся или возвращается, экран светлеет, управление возвращается. Экран не может остаться чёрным: через 15 с переход завершается принудительно. Перезагрузки страницы или всей сцены нет. Весь переход занимает около 1,3 с.

### Мультиплеер

В Camp Z пока нет сетевой части: ни сервера, ни комнат, ни синхронизации. Поэтому кооператив проверить нельзя. Система улучшения к нему подготовлена. Сейчас игра сама выступает хозяином комнаты (`CampAuthority`) и единственным клиентом (`CampSite`, `client_id` 1), а общие ресурсы — золото героя (методы `gold_amount` / `spend` / `refund` у `game.gd`). Сетевой комнате нужно:
- вызывать `request_upgrade`, `client_ready`, `client_failed` и `client_left` из своих RPC;
- рассылать три сигнала всем клиентам (события — словари, их можно передавать как есть);
- отдавать `snapshot()` новому игроку.

Защита от двойного списания и одновременных переходов, ожидание всех клиентов, таймаут для зависших (12 с), откат при ошибке у любого клиента и выдача уровня подключившимся позже проверены в `build/check-camp.gd` на хозяине с двумя имитированными клиентами.

### Добавление уровня

1. Положите GLB в `tools/camps/level-5.glb` (оригинал не меняется) и подготовьте модель для игры:

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_camp_level.py -- tools/camps/level-5.glb 5
godot --headless --path . --import
godot --headless --path . --script res://tools/build_camp_levels.gd -- 5
```

2. Добавьте строку `CampLevelSpec` в `assets/camp/camp_levels.tres` (название, `res://assets/camp/level_5.tscn`, стоимость, прочность, найм) — в инспекторе Godot или текстом.

Больше ничего менять не нужно.

`import_camp_level.py` делает следующее:
- приводит все уровни к одному масштабу (площадка 9,2 м), ставит центр площадки в начало координат, а её пол на уровень земли;
- по сетке лучей сверху (шаг 0,2 м, 3×3 луча на клетку) строит карту высот. Всё выше 0,45 м считается препятствием, клетки собираются в коробки;
- находит костёр по оранжевому цвету текстуры;
- ставит 8 точек появления на открытом полу у костра: не ближе 0,75 м к препятствиям и 1,35 м друг к другу;
- если стены замкнуты, вырезает проём 2 м в южной стене (со стороны, откуда приходит герой) — и в коллизиях, и в копии модели. Так сделано на уровнях 2–4;
- сжимает текстуры: основная 2048 px, нормали и металл/шероховатость 1024 px, JPEG без метаданных.

Итог: 40–47 МБ исходной модели превращаются в 2,5 МБ на уровень. У каждого уровня один материал (один вызов отрисовки) и около 48–50 тыс. треугольников.

### Шкалы здоровья и брони

Над каждым бойцом и зомби висит плашка в стиле GTA: сверху красная шкала здоровья, снизу синяя шкала брони (`scripts/status_bar.gd`). Плашка всегда повёрнута к камере. Все плашки используют один меш и один материал, уровни заполнения передаются как instance-параметры шейдера, поэтому толпа не создаёт копий материала. У зомби тоже есть броня — поле `armor` в `Rules.ENEMIES` (сейчас 0, шкала пустая). Шкалы героя в HUD тоже красная и синяя. Будущие напарники получают плашку одной строкой: `StatusBar.attach(model, высота).show_values(hp_доля, броня_доля)`.

## Модели и звуки

### Исходники

В репозитории лежат только готовые для игры ресурсы (`assets/`) и скрипты, которые их собирают. Исходные загрузки в него не попадают (см. `.gitignore`): FBX персонажей (`tools/characters`), GLB уровней лагеря (`tools/camps`), оружие (`tools/weapons`), зомби-собака и ассет Labrador (`tools/animals`), резервные копии (`tools/backup`) и `tools/ranger_character`. Это около 700 МБ сторонних моделей Mixamo и купленных пакетов, которые нельзя выкладывать в открытый репозиторий. Храните их локально или в приватном хранилище: команды пересборки ниже ожидают их на этих путях. Паки анимаций (Pistol, Rifle, Shooter, Scary Zombie, Creature) тоже хранятся отдельно; в репозитории есть их сконвертированные клипы (`assets/animations/*_source`) и готовые библиотеки.

Из `build/` в репозиторий попадают только скрипты проверок, снимков и замеров (`build/*.gd`). Экспорты, тулчейн, кэш npm, снимки QA и логи остаются локально.

`tools/Camp Z Model Library.blend` содержит 44 редактируемые модели Blender. У героев, бойцов и заражённых есть скелеты для анимации. В игре используются одноимённые GLB из `assets/models` с цветом вершин (`COLOR_0`). Альфа канала заражённых отмечает светящиеся глаза. Перед экспортом отдельной модели поставьте её в мировую точку `(0, 0, 0)`, расположите её начало координат у основания и сохраните имя GLB. Модели смотрят по локальной оси Blender −Y.

Лесник (`ranger.glb`) — второй выбираемый герой (110 HP, скорость 6,0, 85 золота). Это персонаж Mixamo из `tools/characters/ranger.fbx`, собранный тем же конвейером, что и инженер, с переводом в T-позу (см. «Персонажи Mixamo»), поэтому он играет те же паки: пистолет и Pro Rifle Pack для дробовика. Прежняя текстурированная модель без скелета Mixamo сохранена в `tools/backup/ranger_skin.glb`, процедурная — в `tools/backup/ranger_procedural.glb`. `build_models.py` перезаписывает `ranger.glb` процедурной версией, поэтому после него повторите импорт Mixamo.

Доктор (`doctor.glb`, 85 HP, скорость 6,4, 105 золота) — третий выбираемый герой из `tools/characters/doctor.fbx`, собран так же, как Лесник.

### Персонаж и оружие

Сейчас в игре один герой — инженер (`Rules.HEROES`). Оружие игрока (`Rules.WEAPONS`):

- пистолет — выдаётся сразу, герой играет Pistol/Handgun Locomotion Pack;
- дробовик — покупается в меню стройки за 130 золота (клавиша 7). Шесть дробин веером, магазин на 6 патронов. Герой держит его двумя руками и играет Pro Rifle Pack;
- автомат M4 — 170 золота (клавиша 8): частый огонь, 17 урона, магазин 30;
- АК-47 — 200 золота (клавиша 9): 22 урона, чуть медленнее и с большим разбросом, магазин 30;
- винтовка M14 — 240 золота (клавиша 0): 58 урона, точная, дальность 22 м, магазин 15.

Все три винтовки герой держит двумя руками и играет Shooter Pack (`assault_library.res`, профиль `assault`). Цены и характеристики винтовок я выбрал сам, они задаются в `Rules.WEAPONS`.

Бойцы отряда носят по винтовке: следопыт — M4, штурмовик — АК-47, защитник — M14 (поле `weapon` в `Rules.FIGHTERS`). Винтовка определяет модель в руках, звук выстрела и пак клипов: бойцы ходят и стреляют клипами Shooter Pack. Урон, темп и дальность огня бойца остаются от его роли.

Поле `animation` у оружия выбирает пак клипов героя (`ANIMATION_SETS` в `game.gd`: `pistol` → `mixamo_library.res` и профиль `shooter`, `rifle` → `rifle_library.res` и профиль `rifle`). При смене оружия `CharacterAnimator` пересоздаётся под нужный пак. Поле `two_handed` включает хват двумя руками, `muzzle` задаёт расстояние до вспышки. На экране меню инженер стоит у костра с пистолетом.

Модели оружия собираются из присланных файлов (исходники лежат в `tools/weapons`, в экспорт не попадают):

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_weapon.py -- tools/weapons/pistol.glb pistol 0.22 512 3000
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_weapon.py -- tools/weapons/shotgun.glb shotgun 0.95 1024 4000 0.34 0.62
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_weapon.py -- tools/weapons/m4.glb m4 0.86 1024 5000 0.36 0.45
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_weapon.py -- tools/weapons/ak47.glb ak47 0.88 1024 5000 0.36 0.45
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_weapon.py -- tools/weapons/m14.glb m14 1.12 1024 5000 0.30 0.55
```

`import_weapon.py` сам находит ствол (длинная горизонтальная ось) и задний конец (нижняя треть модели), поворачивает дуло по −Y (в Godot это +Z), масштабирует до заданной длины, упрощает сетку и сжимает текстуры в JPEG. Материалы и UV сохраняются. Начало координат ставится туда, где смыкается ладонь стреляющей руки. У пистолета это находится автоматически. Для длинного оружия место хвата задают два последних аргумента: доля длины от заднего конца и доля высоты от низа. У дробовика это шейка приклада за спусковой скобой: 0,34 и 0,62. Пистолет весит 306 КБ, дробовик (50 000 → 4 000 треугольников, 4K → 1024 px) — 0,5 МБ. Модель оружия должна быть в `World.TEXTURED_MODELS`, иначе её перекрасят палитрой.

`World.hold_weapon` калибрует хват по текущей позе. Пистолет ставится в ладонь, стволом вперёд в стойке ожидания. Двуручное оружие направляется от ладони правой руки к ладони левой: клипы Mixamo сами ставят левую руку на цевьё.

### Персонажи Mixamo

Готовые персонажи со скелетом Mixamo переводятся в GLB без изменения скелета, весов и материала. Исходные FBX лежат в `tools/characters`. Сейчас так подключены инженер (`engineer.fbx`), Лесник (`ranger.fbx`), Доктор (`doctor.fbx`), зомби (`zombie.fbx`, `zombie_woman.fbx`, `zombie_kas.fbx`, `zombie_afr.fbx`, `zombie_afr_woman.fbx`, `zombie_chiness.fbx`, `zombie_chiness_woman.fbx`, `zombie_dal.fbx`), Громила (`gromila.fbx`) и Танк (`tank.fbx`). Прежняя процедурная модель инженера сохранена в `tools/backup/engineer_procedural.glb`. Скины всех трёх героев заменены (новый инженер — `inj.fbx`). Все три исходника были в A-позе и переведены в T-позу (`tpose`). Прежние скины лежат в `tools/backup/ranger_v1.*`, `doctor_v1.*` и `engineer_v1.*`.

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/engineer.fbx engineer 0 2048 0 tpose
godot --headless --path . --import
godot --headless --path . --script res://tools/apply_mixamo_retarget.gd -- res://assets/models/engineer.glb
godot --headless --path . --import
```

Лесник, Доктор и Танк сделаны в A-позе (руки опущены на 33°, 43° и 49°). Для них добавьте последний аргумент `tpose`: руки, предплечья и кисти выпрямляются по линии плеч, эта поза запекается в сетку и становится rest-позой скелета. Кости, иерархия и веса не меняются. Rest-поза совпадает с T-позой, от которой записаны клипы Mixamo:

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/ranger.fbx ranger 0 2048 0 tpose
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/doctor.fbx doctor 0 2048 0 tpose
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/tank.fbx tank 2.5 2048 25000 tpose
```

Для толпы передайте рост (0 — по умолчанию), размер текстуры и бюджет треугольников. Зомби собран так:

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/zombie.fbx zombie 0 1024 6000 tpose
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/zombie_woman.fbx zombie_woman 1.68 1024 6000 tpose
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/zombie_kas.fbx zombie_kas 1.74 1024 6000 tpose
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/zombie_afr.fbx zombie_afr 1.74 1024 6000 tpose
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/zombie_afr_woman.fbx zombie_afr_woman 1.68 1024 6000 tpose
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/zombie_chiness.fbx zombie_chiness 1.74 1024 6000 tpose
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/zombie_chiness_woman.fbx zombie_chiness_woman 1.68 1024 6000 tpose
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/zombie_dal.fbx zombie_dal 1.74 1024 6000 tpose
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_mixamo_character.py -- tools/characters/gromila.fbx gromila 2.1 1024 12000 tpose
```

- `import_mixamo_character.py` переносит масштаб и поворот FBX в скелет. Затем он подгоняет рост под прежнего героя (инженер — 1,828 м), ставит ступни на землю и выгружает GLB с весами костей: до 8 на вершину (предел Godot), а для толпы до 4. Веса после ограничения нормализуются. С бюджетом треугольников сетка упрощается схлопыванием рёбер; UV, скелет и rest-поза не меняются, веса интерполируются. Зомби: 49 896 → 6 000 треугольников, текстура 1024 px. Двухкадровый bind-pose Mixamo не выгружается. Текстуры уменьшаются до 2048 px и сохраняются в JPEG без EXIF/ICC: такие JPEG Godot 4.7 не читает. Металличность 1.0 без карты — артефакт импорта FBX: она делает персонажа хромовым, поэтому сбрасывается в 0.
- `apply_mixamo_retarget.gd` записывает в `.import` один и тот же BoneMap (Mixamo → `SkeletonProfileHumanoid`, включая все пальцы, если они есть) с переименованием костей и rest fixer. Повторный запуск на уже настроенном файле сбрасывает настройку: импортируйте проект и запустите скрипт ещё раз. Включён `fix_silhouette`: он приводит rest-позу к T-позе профиля. Без него руки персонажа с опущенными в покое руками (инженер) разъезжались в стороны, потому что клипы Mixamo записаны от T-позы. Опция `remove_tracks/except_bone_transform` выключена: в Godot 4.7.2 вместе с `unimportant_positions` она удаляет все повороты из клипов. Все персонажи и будущая библиотека анимаций получают общий скелет `GeneralSkeleton` с костями `Hips`, `LeftUpperLeg` и т. д., поэтому одни и те же клипы проигрываются на любых пропорциях.
- `world.gd` оставляет таким моделям их материал (`TEXTURED_MODELS`) и через `hold_weapon` вкладывает оружие в правую руку (`BoneAttachment3D`). `actor_pose.gd` распознаёт гуманоидный скелет и качает конечности относительно их rest-поз. Пока нет библиотеки анимаций, работает прежняя процедурная походка.

### Движок анимаций

Движок лежит в `scripts/animation` и не зависит от игры, поэтому его можно переносить в другие проекты Godot 4.

- `AnimationProfile` (`animation_profile.gd`) задаёт роли и подходящие им клипы, а также какие one-shot действуют на верх тела (`upper_actions`), какие на всё тело (`full_actions`) и какие клипы зациклены. Клип ищется без учёта регистра и разделителей: сначала точное имя, затем вхождение слова. Для другой игры создайте свой профиль или `.tres`. Готовые профили (`AnimationProfile.named(...)`):
  - `shooter` — герой с пистолетом (Pistol/Handgun Locomotion Pack): `idle`, `walk`, `run`, `walk_back`, `run_back`, `walk_left`, `walk_right`, `air` (прыжок), `kneel`, а также `aim`, `fire`, `reload`, `hit`, `interact`, `strike`, `dead`. В паке нет клипов выстрела, перезарядки, урона и смерти: эти роли пусты, и игра оставляет для них прежнее поведение. Достаточно положить такие FBX в папку пака и пересобрать библиотеку — роли подхватятся по имени;
  - `rifle` — двуручное оружие (Pro Rifle Pack): `idle`, `aim` (прицельная стойка), шаг, бег и спринт в восьми направлениях (`walk`, `walk_fr`, `walk_right`, `walk_br`, `walk_back`, `walk_bl`, `walk_left`, `walk_fl`, то же для `run` и `sprint`), `air` (`jump loop`), `kneel`, `dead`. Выстрела, перезарядки и урона в паке нет;
  - `assault` — винтовки M4, АК-47, M14 (Shooter Pack): `idle` и `aim` (в паке одна стойка — прицельная), `walk`, `walk_back`, `walk_left`, `walk_right`, `run`, `run_back`, `fire` (`firing rifle`), `air` (`jump forward`), `dead` (`walking to dying`). Направления страйфов в паке подписаны наоборот: по замеру движения корня `strafe` — шаг вправо, `strafe (2)` — влево, профиль учитывает это. Клипы start/stop walking и jump backward не используются. `follow-3.fbx` из архива — персонаж, а не клип, в библиотеку он не попадает;
  - `dog` — четвероногая собака на клипах ассета Labrador (свой скелет из 47 костей, не гуманоидный): `idle` (Idle), `walk` (Trot), `run` (Gallop), `strike` (Bite), `bite` (Bite_Up), `lunge` (Attack), `scream` (Bark), `sniff`, `air` (Jump_Running), `dead` (Death_Fast), `dying` (Death_Slow). Корневая кость `root`. Скорости 1,85 и 2,2 м/с — это скорости рыси и галопа на месте при размере зомби-собаки, их печатает `import_quadruped.py`. Клипы Look и Turn — это аддитивные позы для поворота головы и изгиба тела, а не анимации, поэтому они не импортируются;
  - `zombie` — Scary Zombie Pack: `idle`, `walk`, `run`, `strike` (атака), `bite`, `scream`, `dead`, `dying`, `crawl`, `crawl_run`. Профиль выбрасывает дорожки пальцев: для толпы это ~30 дорожек на персонажа в каждом кадре.
- `CharacterAnimator` (`character_animator.gd`) строит `AnimationPlayer` и `AnimationTree` для любой модели с гуманоидным скелетом. Правило движка: если для роли есть клип из пака, играет только он, ровно как записан. Клипы не смешиваются в промежуточные позы, смена клипа — короткий кросс-фейд. Процедурная анимация (`actor_pose.gd`) остаётся только для ролей и моделей без клипов:
  - походка — узел `Transition` с одним клипом на роль. Роль — темп (`walk`, `run`, `sprint`) плюс направление (вперёд без суффикса, `_fr`, `_right`, `_br`, `_back`, `_bl`, `_left`, `_fl`, см. `AnimationProfile.GAIT_DIRECTIONS`). Направление скорости в осях персонажа выбирает ближайшее направление, для которого в паке есть клип. Затем выбирается темп, которому нужно меньше всего менять скорость. Гистерезис в 12° не даёт клипу мигать на границе направлений;
  - `TimeScale` подгоняет частоту шагов выбранного клипа к скорости персонажа (0,6–1,85×), поэтому ступни не скользят;
  - поза прицеливания и one-shot `fire`/`reload`/`hit`/`interact` действуют только на верх тела. Узлы для ролей без клипа в граф не попадают;
  - `strike` действует на всё тело;
  - переходы земля / воздух / смерть идут с кросс-фейдом.

  Библиотека и граф дерева общие для всех персонажей с одним профилем. Каждый персонаж хранит только свои параметры, что экономит память в WASM.

```gdscript
var animator := CharacterAnimator.attach(model, library, AnimationProfile.mixamo_shooter())
animator.move(speed_m_s, grounded, delta)   # каждый кадр, только вперёд
animator.move_local(Vector2(right, forward), grounded, delta)   # или скорость в осях персонажа (2D-локомоция)
animator.aim(true)
animator.play("reload", 1.4)                # растянуть клип под игровое время
animator.die()
```

- `CrowdAnimator` (`crowd_animator.gd`) — облегчённый аниматор для массовки: один `AnimationPlayer` с кросс-фейдами, без `AnimationTree`. Он выбирает клип ходьбы или бега, которому нужно меньше всего менять темп, и подгоняет скорость клипа под реальную. One-shot растягиваются под игровое время, смерть держит последний кадр. Персонажи дальше 18 м от камеры обновляются 12 раз в секунду. Старт анимации у каждого случайный, чтобы толпа не шагала в ногу.

```gdscript
var zombie := CrowdAnimator.attach(model, zombie_library, AnimationProfile.named("zombie"))
zombie.move(speed_m_s, delta)     # каждый кадр, заодно продвигает анимацию
zombie.play("strike", 0.58)
zombie.die("dying")
```

`attach` возвращает `null`, если у модели нет гуманоидного скелета или в библиотеке нет `idle`. Тогда игра оставляет процедурную анимацию. В Camp Z герой получает `CharacterAnimator` в `start_game`, выстрел, перезарядка, урон и смерть вызывают его роли. Зомби получают `CrowdAnimator` при появлении. Удар запускает `strike`, а время урона остаётся игровым. Убитый зомби сразу выходит из игровой логики, проигрывает `dead` или `dying` и исчезает через 2,6 с.

Библиотека собирается одной командой из папки FBX Mixamo (With Skin или Without Skin):

```powershell
py tools/build_animations.py "C:\путь\к\Pistol_Handgun Locomotion Pack"
py tools/build_animations.py "C:\путь\к\Scary Zombie Pack" --name zombie --profile zombie
py tools/build_animations.py "C:\путь\к\Pro Rifle Pack" --name rifle --profile rifle
py tools/build_animations.py "C:\путь\к\Shooter Pack" --name assault --profile assault
py tools/build_animations.py "C:\путь\к\Creature Pack" --name tank --profile tank
```

`--name` задаёт имя библиотеки (`assets/animations/<name>_library.res`, по умолчанию `mixamo` — библиотека героев), `--profile` — встроенный профиль. Повторный запуск заменяет весь набор клипов.

Внутри скрипт выполняет три шага:

1. `import_mixamo_animations.py` в Blender превращает каждый FBX в GLB с одним клипом в `assets/animations/<name>_source`. Эти папки исключены из экспорта. Файл персонажа с двухкадровой bind-позой пропускается.
2. `apply_mixamo_retarget.gd` даёт клипам тот же BoneMap, что и персонажам.
3. `build_animation_library.gd` собирает `assets/animations/mixamo_library.res`. Он ставит зацикливание по роли и измеряет скорость шага по горизонтальному смещению `Hips`. Затем смещение удаляется из всех клипов, включая атаки: персонажа двигает игра. Скорость клипов «In Place» берётся из `default_speed` профиля.

Имя клипа равно имени файла (`Pistol Walk.fbx` → `pistol_walk`). В конце скрипт перечисляет, какой клип достался какой роли и для каких ролей клипов нет.

### Зомби и производительность

Враги описаны в `Rules.ENEMIES`: модель (`model`) и набор анимаций (`animation` → библиотека и профиль в `ENEMY_ANIMATIONS` в `game.gd`). Обычные враги:

- `zombie` и `zombie_woman`: модели `zombie.glb` (новый зомби, 1,74 м) и `zombie_woman.glb` (1,68 м, чуть быстрее и слабее).
- `zombie_kas`, `zombie_afr`, `zombie_chiness`, `zombie_dal` (1,74 м, характеристики `zombie`) и `zombie_afr_woman`, `zombie_chiness_woman` (1,68 м, характеристики `zombie_woman`). Исходники были в A-позе и переведены в T-позу (`tpose`).
- Все восемь обычных зомби играют Scary Zombie Pack (`zombie_library.res`) и выходят одинаково часто (`Rules.COMMON_ZOMBIES`). Чтобы добавить ещё одного, импортируйте модель командой выше, запустите для неё `apply_mixamo_retarget.gd`, добавьте строку в `ENEMIES`, имя в `COMMON_ZOMBIES` и в `TEXTURED_MODELS` (`world.gd`). Модели `zombie` и `zombie_woman` заменены во второй раз. Самый первый зомби сохранён в `tools/backup/zombie_old.fbx` и `zombie_old.glb`, вторая пара — в `tools/backup/zombie_v2.*` и `zombie_woman_v2.*`.
- `zombie_dog` — зомби-собака (Зомби-собака): 0,78 м в высоту, 24 здоровья, быстрая (118, обычный зомби — 68), кусается на 5 урона. Появляется со второй ночи: 8 % волны, к девятой ночи 22 %. Её цилиндр попадания ниже человеческого, поэтому герой, бойцы и турели целятся в неё ниже (`game.aim_height`); по обычным зомби прицел не изменился.

#### Зомби-собака: модель и анимации

Модель `zombie-dog.glb` пришла без скелета, а ассет Labrador — со скелетом из 47 костей и 19 клипами. Новый скелет и новые анимации не создавались: `tools/import_quadruped.py` надевает на зомби-собаку скелет лабрадора и выгружает её со всеми его клипами.

```powershell
& "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" --background --python tools/import_quadruped.py -- <Labrador_GameAsset>/GLB/Labrador_AllAnimations.glb tools/animals/zombie_dog.glb zombie_dog 0.78 1024 8000 -90
godot --headless --path . --editor --import
godot --headless --path . --script res://tools/build_animation_library.gd -- res://assets/models/zombie_dog.glb res://assets/animations/dog_library.res dog
```

1. Скелет лабрадора масштабируется равномерно (×0,47) и ставится так, чтобы кости четырёх лап встали на лапы модели.
2. Хвост овчарки длиннее и висит иначе, поэтому восемь костей хвоста проводятся по его средней линии с равным шагом. Остальные кости не сдвигаются.
3. Веса считаются автоматически (heat) на замкнутой воксельной копии модели и переносятся на саму модель: сгенерированная сетка незамкнута, и напрямую расчёт не сходится. До 4 костей на вершину.
4. Ключи положения костей масштабируются вместе со скелетом, поэтому клипы не меняются. Модель упрощена с 50 000 до 8 000 треугольников, текстуры 4K → 1024 px. Модель весит 2,5 МБ, библиотека клипов — 1,1 МБ.

`build_animation_library.gd` теперь принимает и один GLB со всеми клипами: дорожки клипов в нём совпадают с путями костей этой модели. Снимки: `build/capture-dog.gd`.
- `gromila` (Громила): усиленный враг ростом 2,1 м на анимациях танка (Creature Pack, профиль `tank`). Бьёт кулаком или с размаха (30 %), не прыгает и не ревёт. 170 HP и 40 брони, урон 15, после смерти выпадает 3 монеты. Появляется со второй ночи: сначала 4 % волны, затем доля растёт на 2 % за ночь, до 18 % (`Rules.enemy_type`).

Все три модели сделаны в A-позе и импортированы с `tpose`: зомби — 6 000 треугольников, Громила — 12 000, у всех текстура 1024 px.

Босс — Танк (`tank`): персонаж Mixamo из `tools/characters/tank.fbx`, переведённый в T-позу, рост 2,5 м, 25 000 треугольников, 4 веса на вершину, текстура 2048 px. Его анимации — Creature Pack (`tank_library.res`, профиль `tank`): ходьба «mutant walking», бег «mutant run», удар «mutant punch», рёв «mutant roaring», смерть «mutant dying», покой «mutant breathing idle». Удар с размаха «mutant swiping» и прыжок-атака «mutant jump attack» тоже используются в бою (роли `swipe` и `jump_attack`). Демонстрация мышц лежит в библиотеке как роль `flex`. Повороты на месте не нужны: игра сама разворачивает тело на ходу.

- Появляется каждую третью ночь, начиная с третьей: на 3-й и 6-й ночи по одному танку, с 9-й — по два, с 18-й — по три (`Rules.bosses`). Выходит, когда половина обычных зомби волны уже появилась. Ночь не кончается, пока танк жив.
- При появлении 2,2 с стоит на краю карты и ревёт, игрок видит уведомление «Танк вышел на лагерь».
- 760 HP и 160 брони (растут с ночами), медленный. По постройкам бьёт в 2,6 раза сильнее, чем по герою. Три атаки (`moves` в `Rules.ENEMIES.tank`). Момент удара взят из самих клипов (`build/probe-tank-clips.gd`):
  - удар кулаком (60 %): 30 урона по одной цели, попадает на 0,38 с, отбрасывает на 0,75 м;
  - удар с размаха (40 %): обе руки, 2,2 с, попадает на 1,17 с. Бьёт ×1,35 всех в радиусе 2 м перед танком (героя и бойцов), отбрасывает на 1,2 м;
  - прыжок-атака: если герой или боец в 4–9 м, танк прыгает к нему, в том числе через стены. Отрывается на 0,55 с и приземляется на 1,7 с. Бьёт ×1,6 всех в радиусе 2,3 м, задевает постройки и лагерь, отбрасывает на 1,5 м. Перезарядка 8 с, первый прыжок не раньше чем через 2 с после рёва. Если в момент приземления герой в прыжке, удар его не задевает.
- Высокий цилиндр попадания (2,45 м), широкая полоска здоровья и брони над головой. После смерти выпадает 12 монет, тело лежит, пока не доиграет клип смерти. Прежние процедурные заражённые (обычный, быстрый, танк, кислотный, крикун, рывок) и их особые способности убраны. Новый тип добавляется записью в `Rules.ENEMIES` с полем `model`. Зомби не отбрасывают солнечную тень: у них есть пятно-тень, а лишний проход по карте теней удваивал их стоимость в толпе.

Фризы в начале и во время игры давала компиляция шейдеров при первом показе материала и загрузка GLB при первом использовании. В WebGL компиляция в разы медленнее. `World.warm_up` за меню один раз рисует под землёй все модели и эффекты игры при включённых солнце, костре и фонаре, а затем удаляет их. Модели остаются в кэше. Выбор героя в меню прогревает его модель. На настольной сборке худший кадр после старта снизился с 265–380 мс до 15–90 мс, `start_game` — с 214 до 5 мс. В прогрев входят герой меню с его `AnimationTree`, пистолет и все клипы обеих библиотек, поэтому первые кадры боя укладываются в 9–23 мс.

`tools/build_models.py` создаёт библиотеку и исходный комплект GLB через `blender --background --python tools/build_models.py`. Запуск генератора обновляет весь комплект. `tools/build_audio.py` аналогично создаёт короткие звуковые эффекты PCM.

Лесной грунт `assets/textures/forest_floor.jpg` создан в режиме генерации ImageGen и оптимизирован для браузера. Промпт генерации

> Use case: photorealistic-natural. Asset type: seamless square albedo material for a real-time original forest survival game. Generate a flat, orthographic, directly overhead edge-to-edge scan of a damp temperate pine forest floor: compact brown soil, dark olive moss broken into many small patches, fine dry conifer needles, a few small gravel fragments, tiny leaf litter. Even overcast lighting, no directionality, no long shadows, no recognizable large landmarks, no horizon, no perspective, no objects projecting out, no frame or text. Smooth, color-matched opposite borders so the square tiles seamlessly on a large 3D terrain. Physically believable fine texture, subdued olive-brown color, medium exposure.

Текстура травяной поляны `assets/textures/meadow_turf.jpg` создана встроенным ImageGen, уменьшена до 512 × 512 и используется вместе с текстурой грунта тропы. Промпт генерации

> Use case: stylized game material. Asset type: seamless square albedo for the lawn of an original colorful 3D campground defense game. Orthographic overhead, completely filled edge to edge with closely cut rolling green turf, spring lime and deep clover-green, softly painted broad patches with very fine short grass strokes clustered irregularly, occasional nearly invisible tiny pale green clover leaves. Friendly high-end animated feature-film art direction, rich pigments, clean shapes, restrained surface detail. Mostly medium yellow-green, with low tonal contrast. Uniform neutral diffuse light. No objects, flowers, streets, cast shadows, depth, highlights, tiling seams, borders, lettering, branding or interface. Precisely continuous opposite borders. This is a repeatable ground color map, not a scene.
