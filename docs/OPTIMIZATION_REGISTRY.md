# Реестр оптимизаций CAMP-Z

Поддерживается всё время жизни проекта (`PERFORMANCE_POLICY.md`, раздел 14). Статусы: **PLANNED**, **IMPLEMENTED**, **VERIFIED** (эффект подтверждён замером), **PARTIAL**, **NOT_APPLICABLE**, **UNSUPPORTED**, **DEFERRED**, **REGRESSION** (внедрение ухудшило, откачено или не внедрено). WASM: «да» — работает в веб-сборке Godot 4.7 `nothreads` + WebGL 2; «нет» — не работает; «—» — не относится. P — приоритет (P0–P3). Пути — от `godot/`. Цифры замеров — `PERFORMANCE_BENCHMARK.md`.

С 2.4.0 мир — компактная арена 132 × 104 м вокруг лагеря в лесу, город выключен флагом `Rules.TOWN_ENABLED` (ADR-0019); с городом мир занимает 240 × 480 м (ADR-0017). Строки про дома, станции, машины и лес участками относятся к режиму с городом. Движение, опоры и укрытия используют собственные пространственные запросы игры. В таблицах отмечены причины статуса NOT_APPLICABLE для отсутствующих механик.

Ограждение 4 в 2.15.0 (IMPLEMENTED). Стена использует 19 экземпляров одной модели в MultiMesh, ворота — один отдельный меш. Облегчённый набор содержит 10 000 треугольников на секцию и 10 831 на ворота до LOD. Импорт стены без сварки раздельных UV-вершин уменьшает растяжение текстур на плоских панелях. Веб-замеры пока не внесены.

Медпункт в 2.17.0 (IMPLEMENTED). На уровнях 2–4 отображается один павильон. В облегчённом наборе каждый павильон содержит 18 000 треугольников до LOD. Модели прогреваются за меню и при улучшении не требуют загрузки. Веб-замеры пока не внесены.

Командный пункт в 2.20.0 (IMPLEMENTED). В веб-наборе каждое новое здание содержит 5 000 треугольников до LOD. На каждом уровне видно одно здание. Смена уровня переиспользует прогрев лагеря, MultiMesh ограждения и пересчёт коллизий по событию. Площадка растёт по уровню командного пункта (ADR-0035). По сравнению манифестов 2.19.1 и 2.20.0 изменённые пакеты занимают 2,55 МБ gzip для S3TC и 2,51 МБ для ETC2. В одинаковом дневном ракурсе на низких настройках Godot Compatibility, RTX 3050 Laptop, 1280×720, уровни 1 → 4 дали 49 → 42 вызова отрисовки и P95 4,3 → 3,8 мс. Память по мониторам Godot составила 83,4 МБ RAM и 189,1 МБ VRAM на всех уровнях. Это замер настольного рендера внутри одной версии игры.

Оружейка в 2.21.0 (IMPLEMENTED). Три новых павильона содержат по 5 000 треугольников в веб-наборе, текстуры цвета и нормалей ограничены 1024 px, карта металличности и шероховатости — 512 px. На каждом уровне рисуется один павильон. Витрина, ящики, фонарь и оружейник переиспользуются на всех уровнях, для бокового прилавка используется существующая модель стола. Новые павильоны входят в прогрев лагеря и сменяют друг друга по событию улучшения. По сравнению манифестов 2.20.1 и 2.21.0 изменённые пакеты занимают 2,63 МБ gzip для S3TC и 2,60 МБ для ETC2. Пробник PCK подтвердил первый и повторный запуск.

Дробление веб-пакетов в 2.19.0 (IMPLEMENTED). В манифесте 132 логических PCK вместе с `index.pck`. В локальном Edge первый вход запросил 122 дополнительных обязательных PCK (116 МБ по счётчику), повторный — ноль. При выборе вступления запрошены два пакета: герой и общая музыка. Тестовая правка экспортного импорта медпункта 3 изменила один пакет, около 1,62 МБ gzip на S3TC и 1,57 МБ на ETC2 при сравнении манифестов. Замеры кадра и первого запуска на телефоне пока не внесены. См. `PCK_PACKAGING.md`.

Сторожевые посты ограждения в 3.16.3 (VERIFIED для CPU нативной сборки). При смене уровня одна сцена башни даёт меши и локальные преобразования для семи мест в MultiMesh. Коллизии, позиции охраны, количество экземпляров и скрытие отдельных разрушенных постов не меняются, дополнительная сцена не остаётся в памяти. Windows, RTX 3050, Godot 4.7.2 Compatibility, 1280×720: медиана сборки постов на II/III/IV — 0,450/0,371/0,349 → 0,231/0,195/0,188 мс (11 проходов после прогрева). Весь пересчёт лагеря — 25,8/27,5/26,8 → 24,9/26,0/26,4 мс. Этот замер не объясняет и не подтверждает устранение более длинной задержки в браузере.

Первый показ 3D-лагеря в браузере в 3.16.3 (VERIFIED на одном профиле Edge). Оставляем статическое меню поверх первой отрисовки и подаём видимые объекты небольшими группами одинаковых мешей и материалов. Каждый объект возвращает исходную маску отрисовки; модели, свет, коллизии и последующий прогрев не отключаются. В двух чистых профилях Edge / ANGLE D3D11 (Intel Iris Xe, 1258×662 CSS, S3TC) диагностическая сборка дала 128,0 → 56,1 с до готовности и 77,3 → 7,1 с для самого длинного промежутка между кадрами. Это сравнение одной машины; длительность запуска зависит от видеодрайвера и его кэшей.

## 1. Игровой мир

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| World Streaming | загрузка/выгрузка участков | NOT_APPLICABLE | да | P3 | — | мир 240 × 480 м ~100 МБ RAM (2.2.0); невидимое отсекает дальняя плоскость камеры, синхронная подгрузка в вебе дала бы фризы (ADR-0007, ADR-0017) | — |
| Chunk-Based World | карта из чанков | REGRESSION | да | P3 | scripts/world.gd (откачено) | примитивы +20%, draw calls ×2 (ADR-0002) | больше вызовов, двойной проход теней |
| Spatial Partitioning | быстрый поиск ближайших | IMPLEMENTED | да | P1 | world.gd `terrain_cells`, `cell()`; game.gd `separation_grid` | клетки 4 м для ландшафта, 1,6 м для расталкивания зомби | — |
| Коллизии зданий | движение, опора и попадания у домов и станций | IMPLEMENTED | да | P1 | `residence_layout.gd`, world.gd `TerrainBox`, game.gd `terrain_movement`, squad.gd `path_between` | замеры в `PERFORMANCE_BENCHMARK.md` | стены и поверхности используют сетку ландшафта. Поиск пути использует сетку отряда |
| Расширенная арена поселения | грунтовые улицы, группы леса на окраинах, обновление временных препятствий | VERIFIED | да | P1 | `residence_layout.gd`, `world.gd`, `ground.gdshader`, `squad.gd` | `check-settlement.gd`, замеры 1.37.0 | одна маска дорог. Сетка постоянных препятствий готовится за меню. На окраинах небольшие группы деревьев отсекаются камерой |
| Модульный лагерь | одна сцена `assets/camp/Camp.tscn`; модули с метаданными `structure`/`level` показываются по уровню своей постройки (ADR-0015, ADR-0016); с 2.11.0 уровень 1 — своя сцена `CampLevel1.tscn` (ADR-0030): смена сцены при завершении уровня, одновременно загружена одна сцена, забор уровня 1 — 32 панели одним MultiMesh | VERIFIED | да | P1 | `scripts/camp/camp.gd`, `camp_config.gd`, `camp_level_spec.gd`, `check-camp.gd`, `check-camp-levels.gd` | замеры 2.0.0, 2.3.0 и 2.7.0 в `PERFORMANCE_BENCHMARK.md`: уровень лагеря 2 — +50 вызовов, +0,3 мс GPU (высокое), узлы +46; уровень 3 — +40 вызовов, +0,05 мс GPU (средняя), узлы +82, завершение 8,8 мс | общие модели, без скриптов и `_process`; ось `camp_level` (ADR-0018) — объекты уровня лагеря в той же сцене; частокол (16 панелей новой модели по 2000 треугольников с 2.9.0, было 33 по 1200; модуль `batch`) — один MultiMesh; уровень 3 (ADR-0023): стальной забор — 27 панелей по 2500 треугольников одним MultiMesh (с 2.9.0, было 37 карточек с альфа-маской); высокое ограждение и закрытые ворота (ADR-0025) — тот же MultiMesh с масштабом экземпляров, без новых узлов, заменяемое скрыто (`camp_level_until`), 7 моделей 10,4 млн → 18 тыс. треугольников, 602 → 3,9 МБ |
| Состояние лагеря отдельно от сцены | `CampState` (данные, 5 таймеров) тикает без сцены; сцена перестраивается только при смене уровня, разрушении, восстановлении; удар меняет только числа | VERIFIED | да | P1 | `scripts/camp/camp_state.gd`, `Game.show_camp`, `check-structures.gd` | `profile-tick`: шаг лагеря с тремя охранниками 0,34 мс/кадр, медленных тиков 0 (было 15) | повторный `show_structures` с теми же уровнями ничего не делает |
| Упрощённая охрана вдали | охрана лагеря не считается дальше 45 м от героя без зомби у лагеря, идут только таймеры возврата | IMPLEMENTED | да | P2 | `scripts/camp/camp_guards.gd` | — | тела, пути и выстрелы — общие с отрядом |
| Меню палатки за меню загрузки | ~150 элементов меню строятся в очереди `Game.stream` (пункт `menus`) и один раз рисуются на холсте сцены прогрева (`World.stage_canvas`); в открытом меню меняется только текст (2.4.2) | VERIFIED | да | P2 | `scripts/camp/camp_menu.gd`, `game.gd` `stream`, `world.gd` `stage_canvas/unstage_canvas` | веб, первое открытие: 12 программ, 1394 мс → 0 программ, худший кадр 42 мс (WEB_FIRST_AUDIT §5) | узлы меню живут с начала забега (было: ленивое создание, узлов днём 519 → 360); закрытое меню не обновляется |
| Лес участками (ADR-0017) | новый лес к югу от города: участки 45 × 45 м, свой MultiMesh на вид; камера отсекает вне обзора и дальше 85 м, на средней/низкой/минимальной качестве участки дальше 95/80/68 м не рисуются (`Quality.PRESETS.forest_range`) | VERIFIED | да | P1 | `scripts/forest_layout.gd`, world.gd `make_wild_forest`, `set_forest_range`, `perf/quality.gd` | у лагеря на высоком: draws 182 → 209, GPU +0,6 мс, узлы 351 → 632, RAM +14 МБ, VRAM в пределах шума; на низком draws 146 → 139 (PERFORMANCE_BENCHMARK, 2.2.0) | +2 500 препятствий-деревьев в клетках, ~280 узлов-пакетов |
| Общие атласы зданий | фасады и интерьеры семи домов и трёх станций | VERIFIED | да | P1 | `assets/buildings/exterior_atlas.jpg`, `assets/buildings/interior_atlas.jpg`, `check-models.gd` | замеры 1.38.0 в `PERFORMANCE_BENCHMARK.md` | два материала на здание в прежнем MultiMesh. До 1000 треугольников на интерьер дома или медпункта, до 2500 на интерьер завода или участка |
| Парковки транспорта | девять статических машин и их укрытия | VERIFIED | да | P1 | `tools/import_prop.py`, `world.gd`, `residence_layout.gd` | GLB 830 → 3,9 МБ, замеры 1.39.0 в `PERFORMANCE_BENCHMARK.md` | один материал на машину, общая партия контактных теней и типовые коллизии в сетке ландшафта |
| Ожидающие бойцы | поиск и найм выживших в домах | VERIFIED | да | P1 | `squad.gd`, `residence_layout.gd` | дневная сцена 354 → 310 узлов в 1.41.0 | трое выживших в разных домах, модели скрыты до входа в комнату или обнаружения |
| Дневные встречи и охрана | ограниченная очередь найма и восемь неподвижных постов | VERIFIED | да | P1 | `survivor_config.gd`, `squad.gd`, `game.gd`, `tools/build_web.py` | P99 первой волны 4,1 → 4,2 мс, `check-survivors.gd` проходит восемь маршрутов | до шести ожидающих, поиск на событии рассвета, повторные маршруты и боевые запросы ограничены таймерами |
| Только лагерь (ADR-0019) | компактная арена вокруг лагеря, город не ставится, не грузится и не попадает в веб-пакеты | IMPLEMENTED | да | P0 | `rules.gd` `TOWN_ENABLED`/`ARENA`, `world.gd` `make_town`, `tools/build_web.py` `TOWN_ONLY`/`NOT_SHIPPED` | см. PERFORMANCE_BENCHMARK, «2.4.0» | городские механики (найм в домах, охрана поселения) ждут возвращения города |
| Лес клетками отсечения (ADR-0019, 2.4.1) | лес вокруг арены строится целиком, но раскладывается на 3 × 3 клетки по ~68 × 59 м, у каждой свой MultiMesh на вид | VERIFIED | да | P0 | `forest_layout.gd` `CULL_CELLS`, `world.gd` `make_wild_forest` | A/B одним пакетом против клеток: GPU 2,73 → 1,72 мс, CPU рендера 1,26 → 1,03 мс, P95 3,6 → 2,6 мс, +24 вызова отрисовки | 4 × 4 даёт ещё −7% GPU за +17 вызовов, в вебе вызовы дороже; с ADR-0029 пакеты обеих веток зарегистрированы в `forest_chunks`, эффективная дальность — у стены тумана |
| Облегчённые модели (ADR-0019) | упрощение сеток по бюджетам `ModelSet.BUDGETS`, тот же скелет, клипы и материалы | IMPLEMENTED | да | P0 | `model_set.gd`, `tools/optimize_models.gd`, `assets/*-optimized` | см. «2.4.0» | герои и персонал вблизи проще; бюджеты поднимаются в одном месте; растительность (сосна, клён, камни, кусты, трава, цветы) копируется без изменений — 2.4.0 упрощал деревья и терял альфу атласа листвы (PNG → JPG) |
| Ограничение размеров текстур моделей | 2.10.0 (ADR-0027): крупные постройки цвет 2048 / normal 1024, остальные модели 1024, metal/roughness 256–512, мелкие предметы 512; иконки HUD `hud_health_icon`, `hud_armor_icon`, `stamina_lightning` — 64 px без потерь (2.4.2, **с согласия владельца**); ресурсы города не попадают в пакеты при выключенном городе | VERIFIED | да | P0 | `tools/texture_budget.py` | 2.10.0: VRAM ночной волны 184 → 179 МБ при текстурах в 2–4 раза крупнее (за счёт сжатия) | лимиты считаются от веса загрузки |
| Сжатие текстур в видеопамяти (ADR-0003 → ADR-0027) | текстуры моделей `compress/mode=2`: S3TC на ПК, ETC2 на телефонах (**с разрешения владельца**, 2026-12-11) | VERIFIED | да | P0 | `tools/texture_budget.py`, `export_presets.cfg` | `profile-stats --camp=3`: VRAM 183,8 → 179,1 МБ; веб (Chrome): день 199 → 193 МБ | блочные артефакты на градиентах |
| Пакеты по формату текстур | `menu`/`content` экспортируются с S3TC и с ETC2 (`*.etc2.pck`); страница проверяет `WEBGL_compressed_texture_s3tc` и качает только свою пару | VERIFIED | да | P0 | `tools/build_web.py`, `tools/pack_web.py` | Chrome: выбран `s3tc`, качаются только `menu.pck.gz`, `content.pck.gz` | сборка вдвое дольше; ветка ETC2 на телефоне не проверена |
| Пакеты в gzip | `<имя>.pck.gz`, распаковка `DecompressionStream` в `web_shell.html`, без него — обычный пакет | VERIFIED | да | P1 | `tools/pack_web.py`, `tools/web_shell.html` | menu 67,2 → 48,9 МБ, content 42,1 → 32,8 МБ | — |
| LOD мешей и бюджеты GLB | `meshes/generate_lods` у всех GLB; бюджеты `ModelSet.BUDGETS` подняты к оригиналам: постройки лагеря 3–24 тыс. из исходников 1,5 млн, герои 30 тыс., персонал 20 тыс., зомби/бойцы/оружие — оригиналы | VERIFIED | да | P0 | `scripts/model_set.gd`, `tools/import_prop.py`, `tools/optimize_models.gd`, `build/check-models.gd` | ночная волна: примитивы 353 → 827 тыс., GPU 1,77 → 2,04 мс, P99 5,9 → 5,1 мс; веб, ночь: P95 16,7 мс | первая загрузка ~35 → ~84 МБ (согласовано с владельцем) |
| Distance-Based Activation | активация по дистанции | PARTIAL | да | P2 | animation/crowd_animator.gd | анимации толпы по дистанции | — |
| Simulation Radius | радиус полной симуляции | NOT_APPLICABLE | да | P3 | — | все зомби идут к лагерю, все важны | — |
| Predictive Loading | загрузка по направлению движения | NOT_APPLICABLE | да | P3 | — | нет территории для подгрузки | — |
| Background Resource Loading | загрузка без блокировки | VERIFIED | частично (без потоков) | P0 | game.gd `stream`, camp/camp_site.gd | старт веб 347 → 76 мс | в вебе загрузка синхронна — делается за меню/под затемнением |
| Incremental Chunk Loading | создание по кадрам | IMPLEMENTED | да | P1 | game.gd `stream_queue` (6 мс/кадр за меню) | — | меню чуть дольше догружает |
| Chunk Caching | кэш посещённых участков | NOT_APPLICABLE | — | P3 | — | — | — |
| Chunk Hysteresis | разные дистанции загрузки/выгрузки | NOT_APPLICABLE | — | P3 | — | — | — |
| Priority-Based Streaming | важное первым | IMPLEMENTED | да | P1 | tools/pack_web.py (index → menu → content), game.gd порядок `stream_queue` | меню видно до загрузки контента | — |
| World State Serialization | состояние выгруженного | NOT_APPLICABLE | — | P3 | — | ничего не выгружается | — |
| Deterministic World Generation | процедурное по seed | IMPLEMENTED | да | P2 | world.gd `make_forest` (seed 839971) | один и тот же лес | — |
| Scene Activation Budget | лимит активаций за кадр | PARTIAL | да | P2 | game.gd `STREAM_BEHIND_MENU_MS` | бюджет загрузки 6 мс/кадр | — |

## 2. Рендеринг

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Frustum Culling | вне камеры не рисовать | IMPLEMENTED | да | P0 | движок | встроено | мультимеш отсекается целиком |
| Occlusion Culling | скрытое препятствиями | UNSUPPORTED | нет | — | — | в Compatibility нет | — |
| Distance Culling | далёкое не рисовать | VERIFIED | да | P1 | world.gd `camera.far`, `apply_forest_range` (ADR-0029) | `profile-stats.gd` (2.10.2, авто «средняя»): день примитивы 254 136 → 240 593, вызовы 161 → 145; ночь 278 223 → 256 990, вызовы 170 → 144 | far и дальность леса останавливаются у стены тумана + запас; отсекаемое уже чистый цвет тумана |
| Visibility Range Management | дальности видимости | REGRESSION | да | P2 | — | трава ~0,1 тыс. примитивов: выигрыша нет (для леса дальность работает — см. «Лес клетками отсечения» и ADR-0029) | — |
| Screen-Space Culling | мелкое на экране | NOT_APPLICABLE | — | P3 | — | мелкий декор почти бесплатен | — |
| MultiMesh Instancing | одинаковые модели одним вызовом | VERIFIED | да | P0 | world.gd `batch_mesh` | ~1150 объектов окружения в ~20 вызовах | — |
| Караульные посты | семь экземпляров одной поверхности используют один MultiMesh | IMPLEMENTED | да | P1 | camp.gd, camp_guards.gd (ADR-0036, ADR-0037) | браузерный GLB до 5000 треугольников, текстуры до 1024 × 1024 | при прогреве материал каждого уровня рисуется один раз. Подходы пересчитываются при перестройке коллизий |
| GPU Instancing | повторное использование геометрии | IMPLEMENTED | да | P0 | через MultiMesh | — | — |
| Static Batching | слияние статики | NOT_APPLICABLE | да | P3 | — | окружение уже инстансировано | — |
| Material Batching | группировка по материалу | IMPLEMENTED | да | P1 | world.gd общие `paint`, `foliage_paint`… | — | — |
| Material Sharing | общие экземпляры материалов | IMPLEMENTED | да | P1 | world.gd `model_material` | — | — |
| Mesh Resource Sharing | одна геометрия на объекты | IMPLEMENTED | да | P1 | world.gd `model_cache` | — | — |
| Texture Sharing | без дублей текстур | IMPLEMENTED | да | P1 | ресурсы GLB, кэш загрузчика | — | — |
| Texture Atlasing | атласы | DEFERRED | да | P3 | — | меняет UV моделей — запрещено без владельца | — |
| Draw Call Optimization | меньше вызовов | VERIFIED | да | P1 | MultiMesh, quality.gd (тени) | low: 113 → 92 днём | — |
| Render State Optimization | меньше переключений | PARTIAL | да | P2 | общие материалы | — | — |
| Overdraw Reduction | меньше перерисовки | PARTIAL | да | P1 | world.gd `cut_out` (альфа-отсечение вместо смешивания) | деревья ~40% кадра | — |
| Transparency Optimization | дешёвая прозрачность | IMPLEMENTED | да | P1 | world.gd `cut_out` | без сортировки листвы | края листьев жёстче |
| Camera Far Plane Management | дальность камеры | VERIFIED | да | P1 | world.gd `FAR`, `fog_depth_end + FOG_FAR_MARGIN` (ADR-0029) | см. Distance Culling; на рассвете far = 76 м (проверка `check-nights.gd`) | раньше far сокращала только туманная ночь; теперь всегда у стены тумана |
| Render Layer Management | слои рендера | IMPLEMENTED | да | P2 | world.gd `WARM_LAYER` (прогрев) | — | — |
| Кадр без ожидания GPU-процесса (ADR-0021) | шаблон страницы отвечает на `getParameter(SCISSOR_TEST)` из учёта `enable`/`disable`; Emscripten больше не ждёт GPU-процесс при выводе каждого кадра (2.4.4) | VERIFIED | да | P0 | `tools/web_shell.html` | A/B на живой странице: основной поток 14,1 → 4,7 мс; веб 2.4.3 → 2.4.4 («низкая»): ночь 46,6 → 67,6 FPS, P95 31,8 → 25,2 мс, P99 34,8 → 29,7 мс, день P95 30,9 → 15,8 мс | при обновлении Godot повторить профиль `getParameter` |
| Dynamic Resolution Scaling | адаптивное 3D-разрешение | VERIFIED | да | P1 | perf/quality.gd (`scale`, `density_cap`) | 3D-масштаб 1,0/0,9/0,8/0,62 × ограничение DPR | мягче картинка на низких уровнях, HUD чёткий; в Chrome на ANGLE Direct3D 11 отключено (`Quality.scaling_allowed`): там уменьшенный масштаб медленнее полного (Iris Xe: 100% — 20,8 мс, 80% — 48,6 мс), 2.4.1. Уменьшение DPR холста как замена (2.4.2) тоже не помогает: P95 21 → 27,7 (0,8) → 27,4 мс (0,6), не внедрено |
| Post-Processing Optimization | без лишних постэффектов | IMPLEMENTED | да | P2 | world.gd (только тонмаппинг, туман) | glow/SSAO/SSR не используются | — |
| Reflection Optimization | без дорогих отражений | IMPLEMENTED | да | P2 | — | отражений нет | — |

## 3. Визуальные иллюзии

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Distance Fog | маскировка границы | IMPLEMENTED | да | P1 | world.gd `environment.fog_*` | — | — |
| Environmental Occlusion | лес ограничивает обзор | IMPLEMENTED | да | P2 | world.gd лес по краю арены | — | — |
| Hidden Spawn System | появление вне взгляда | PARTIAL | да | P2 | game.gd `spawn_enemy` (край арены, лес, туман) | — | — |
| Hidden Despawn System | исчезновение незаметно | PARTIAL | да | P2 | game.gd трупы (`CORPSE_TIME`) | — | — |
| Visual State Persistence | состояние при повторном показе | NOT_APPLICABLE | — | P3 | — | ничего не выгружается | — |
| Ambient World Simulation | ощущение живого мира | PLANNED | да | P3 | — | — | — |
| Ambient Sound Illusion | далёкие звуки | PLANNED | да | P3 | — | — | — |
| Fake Distant Events | имитация далёких событий | PLANNED | да | P3 | — | — | — |
| Transition Masking | маскировка загрузки | IMPLEMENTED | да | P0 | меню загрузки | одна сцена лагеря загружается за меню | — |
| Camera-Aware Activation | учёт направления камеры | IMPLEMENTED | да | P1 | world.gd `stage_spot` (прогрев в кадре), crowd_animator.gd (видимость) | — | — |

## 4. Освещение

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Baked Lighting | запечённый свет | NOT_APPLICABLE | да | — | — | цикл дня и ночи с динамическим светом | — |
| Lightmap Optimization | лайтмапы | NOT_APPLICABLE | да | — | — | — | — |
| Blob Shadows | простые тени под персонажами | VERIFIED | да | P1 | world.gd `add_shadow`, `shadow_plane` | остаются при выключенных тенях солнца | — |
| Shadow Distance Culling | тени только вблизи | VERIFIED | да | P1 | perf/quality.gd `shadow_distance`; ночью ×0,55 (`World.shadow_distance_base`, ADR-0029) | high 34 м, medium 24 м днём; ночью 18,7 / 13,2 м; `check-perf.gd` | дальние тени исчезают раньше; ночью — за стеной тумана их не видно |
| Shadow Resolution Scaling | разрешение карт теней | PARTIAL | да | P1 | perf/quality.gd (каскады 2 → 1 → выкл.) | тени = 45% примитивов днём на среднем (probe-prims, 2.10.2) | размер атласа по уровню не задаётся |
| Dynamic Light Budget | лимит источников | IMPLEMENTED | да | P2 | world.gd (солнце, костёр, налобный фонарь), `Camp.tscn` (керосиновый фонарь только ночью; на уровнях лагеря 2 и 3 — ещё три электрических, только ночью, `World.set_electric`; на уровне 3 прожекторы заменяют фонари) — до 7 | шаг света 0,04 мс/кадр с уровнем 2 и без (PERFORMANCE_BENCHMARK, 2.3.0) | фонарь лагеря освещает только слой `Camp.PROP_LAYER`, без теней |
| Light Distance Culling | далёкий свет выкл. | IMPLEMENTED | да | P2 | `omni_range`/`spot_range` | — | — |
| Light Influence Optimization | малый радиус света | IMPLEMENTED | да | P2 | world.gd костёр 11,5 м, налобный фонарь 17 м, фонарь лагеря 3,4 м, электрические фонари уровня 2 — 6 м, без теней, только `Camp.PROP_LAYER` | — | — |
| Emissive Material Illusion | свечение без света | IMPLEMENTED | да | P2 | game.gd `glow` (золотые зомби, мутант), шейдер вспышки | — | — |
| Reflection Probe Optimization | пробы отражений | NOT_APPLICABLE | — | — | — | проб нет | — |

## 5. Физика

Godot-физика не используется: столкновения и лучи — свои, в 2D (`game.gd`, `camp/camp_level.gd`).

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Physics Sleeping | сон тел | NOT_APPLICABLE | — | — | — | тел нет | — |
| Distance-Based Physics | физика по дистанции | NOT_APPLICABLE | — | — | — | — | — |
| Simplified Collision Shapes | простые коллизии | IMPLEMENTED | да | P1 | круги, прямоугольники, коробки лагеря (`camp/camp.gd` собирает их из AABB видимых модулей при смене стадии) | 54 коробки лагеря против 57 в 1.44.0; частокол уровня 2 — коробки по панелям из данных MultiMesh (`pieces`) | наклонный объект режется на 2–4 коробки |
| Collision Layer Filtering | фильтр слоёв | NOT_APPLICABLE | — | — | — | — | — |
| Collision Mask Optimization | маски | NOT_APPLICABLE | — | — | — | — | — |
| Static Body Optimization | статические тела | NOT_APPLICABLE | — | — | — | — | — |
| Physics Broadphase Optimization | отсев пар | VERIFIED | да | P0 | game.gd `obstacle_hit`, `resolve_enemy_hits`; camp_level.gd `segment_hit`, `push_out` | отсев по габаритам, результат совпадает на 400 тыс. случаев | — |
| Raycast Budgeting | лимит лучей | VERIFIED | да | P0 | game.gd `SEARCH_AGAIN`, `nearest_target` | игрок 1,66 → 0,34 мс/кадр | новый видимый враг замечается до 0,1 с позже, если до этого никого не было видно |
| Hitscan Optimization | лучи вместо тел | IMPLEMENTED | да | P1 | game.gd шаг пули — луч | — | — |
| Ragdoll Budget | лимит рэгдоллов | NOT_APPLICABLE | — | — | — | рэгдоллов нет (клип смерти) | — |
| Corpse Freezing | заморозка трупов | IMPLEMENTED | да | P2 | game.gd `corpses` (только клип, без логики), исчезают по таймеру | — | — |
| Physics Query Caching | повторное использование | IMPLEMENTED | да | P1 | camp_level.gd `cache_bounds`, game.gd `cache_targets` | — | — |
| Physics Tick Management | частота шага | IMPLEMENTED | да | P1 | game.gd `MAX_STEP` 1/30, `MAX_FRAME` 0,1 | — | — |
| Area Monitoring Optimization | Area3D | NOT_APPLICABLE | — | — | — | Area3D нет | — |
| CCD Optimization | непрерывная проверка | IMPLEMENTED | да | P2 | пули проверяются отрезком пути | — | — |

## 6. Искусственный интеллект

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| AI Sleeping | сон неактивных | NOT_APPLICABLE | — | — | — | все зомби активны и идут к цели | — |
| AI Simulation LOD | решения по дистанции и участию в бою | IMPLEMENTED | да | P2 | game.gd `refresh_enemy_ai`, `ai_interval` (ADR-0028) | `check-ai-lod.gd`; `profile-tick.gd`: enemies 1,89 → 1,74–1,81 мс/кадр, худший 6,1 → 5,2–6,0 мс, медленных тиков 1 → 0; `profile-ai-lod.gd` (90 врагов на подходе): 6,30 → 6,18 мс/шаг | движение, террейн, разделение, удары, пины и урон идут каждый тик как раньше; выбор цели у дальних отстаёт не более чем на 0,25 с и обновляется сразу в радиусе боя, после попадания и при ожидающем прыжке; баланс и числа не меняются, от качества графики не зависит |
| AI Tick Rate Scaling | частота hunt-решений по расстоянию | IMPLEMENTED | да | P2 | game.gd `AI_NEAR_DIST`/`AI_MID_DIST`/`AI_MID_REFRESH`/`AI_FAR_REFRESH`, `damage_enemy` | `check-ai-lod.gd` (счётчик `ai_decisions`): до 20 м — каждый тик, 20–45 м — ~10/с, дальше — ~4/с; `profile-ai-lod.gd`: ~4000 решений за прогон вместо 27000 при решении каждый тик | ставки — константы логики, а не `Quality.PRESETS` (проверено в `check-ai-lod.gd`); выигрыш шага мал, потому что основную стоимость теперь дают движение и террейн, которые идут каждый тик по дизайну |
| AI Time Slicing | ИИ по кадрам | PLANNED | да | P2 | — | — | — |
| Staggered AI Updates | без одновременных обновлений | PARTIAL | да | P2 | squad.gd `search_delay`, `path_delay` | — | — |
| AI Activation Radius | зона полного поведения | NOT_APPLICABLE | — | — | — | арена мала | — |
| AI State Persistence | состояние неактивных | NOT_APPLICABLE | — | — | — | — | — |
| Data-Oriented AI Simulation | данные вместо узлов | PARTIAL | да | P2 | game.gd `class Enemy` (данные), узел — только модель | — | — |
| Event-Driven AI | по событиям | PARTIAL | да | P2 | удары/прыжки по таймерам | — | — |
| Perception Budgeting | лимит проверок зрения | VERIFIED | да | P0 | game.gd `nearest_target`, `SEARCH_AGAIN`; squad.gd `search_delay` | турели 0,65 → 0,06 мс/кадр | см. Raycast Budgeting |
| Target Search Optimization | поиск через индекс | VERIFIED | да | P0 | game.gd `in_range` (сортировка, ближний первым), `cache_targets` | зомби 3,18 → 2,32 мс/кадр | — |
| Pathfinding Budget | лимит маршрутов | IMPLEMENTED | да | P2 | squad.gd `path_delay` 0,37 с | — | — |
| Pathfinding Throttling | реже пересчёт | IMPLEMENTED | да | P2 | squad.gd | — | — |
| Path Caching | повторное использование маршрута | IMPLEMENTED | да | P2 | squad.gd `path_goal` | — | — |
| Shared Pathfinding | общий маршрут | NOT_APPLICABLE | — | — | — | зомби идут напрямую, маршрут только у 3 бойцов | — |
| Navigation Region Streaming | регионы навигации | NOT_APPLICABLE | — | — | — | одна сетка `AStarGrid2D` | — |
| Crowd Simulation Budget | групповое поведение | IMPLEMENTED | да | P1 | game.gd `separate_enemies` (сетка 1,6 м, только соседние клетки) | враги 1,73 мс/кадр в бою вместе с расталкиванием (`profile-tick.gd`, 1.18.0) | — |
| Spawn Director | управление появлением | IMPLEMENTED | да | P1 | game.gd, `Rules.MAX_ENEMIES` 170, ночи (`scripts/night`) | — | — |
| Off-Screen Simulation | упрощённо вне кадра | PARTIAL | да | P2 | crowd_animator.gd (анимации вне кадра 2–4 раза/с) | — | — |

## 7. Анимации

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Animation Culling | невидимые реже | IMPLEMENTED | да | P1 | crowd_animator.gd `hidden_rate` | — | — |
| Animation Tick Rate Scaling | дальние реже | VERIFIED | да | P1 | crowd_animator.gd `far_rate`, quality.gd | 12/10/8/6 поз/с по уровням | дальние движения чуть дискретнее |
| Animation Simulation LOD | сложность по дистанции | IMPLEMENTED | да | P1 | CrowdAnimator (AnimationPlayer) вместо AnimationTree у зомби | — | — |
| Skeleton Update Optimization | без лишних обновлений | IMPLEMENTED | да | P1 | ручной `advance` в CrowdAnimator | — | — |
| Animation Sleeping | пауза неактивных | PARTIAL | да | P2 | трупы держат последний кадр | — | — |
| Animation State Caching | состояние при отключении | IMPLEMENTED | да | P2 | `pending` в CrowdAnimator | — | — |
| Animation Resource Sharing | общие ресурсы | IMPLEMENTED | да | P1 | общие AnimationLibrary (`library_at`, `zombie_library`) | — | — |
| Animation Tree Optimization | без лишних ветвей | IMPLEMENTED | да | P2 | animation/character_animator.gd (общий граф) | — | — |
| IK Optimization | без IK у дальних | NOT_APPLICABLE | — | — | — | IK нет | — |
| Animation Preloading | загрузка заранее | IMPLEMENTED | да | P1 | game.gd `stream_queue` ("lib:") | — | — |
| Animation Warmup | подготовка состояний | IMPLEMENTED | да | P1 | прогрев моделей со скелетами | — | — |
| Animation Update Staggering | распределение по кадрам | IMPLEMENTED | да | P2 | случайная фаза и независимые `pending` у членов толпы | — | — |

Игровые события (попадания, атаки, перезарядка) идут от игровых таймеров, а не от анимаций, поэтому LOD анимации их не теряет.

## 8. Память

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Object Pooling | повторное использование | IMPLEMENTED | да | P1 | game.gd `pooled/release`, `pooled_enemy/release_enemy` | — | — |
| Enemy Pooling | пул тел врагов по виду (до 24 на вид): тело, `CrowdAnimator` (`reuse`), тень и полоска переиспользуются; трупы возвращаются в пул (2.4.2) | VERIFIED | да | P1 | game.gd `enemy_pool`, `pooled_enemy`, `release_enemy`; animation/crowd_animator.gd `reuse`; `check-perf.gd` | `build/profile-pool.gd`: спавн 1,00 → 0,12 мс (зомби), 1,04 → 0,12 (собака), 0,85 → 0,10 (охотник), 1,34 → 0,14 (танк) | скрытые тела в пуле — до 24 узлов на вид; пул очищается в `clear_run` |
| Projectile Pooling | пул снарядов | IMPLEMENTED | да | P1 | game.gd `tracer_pool` | — | — |
| Particle Pooling | пул эффектов | IMPLEMENTED | да | P1 | game.gd `effect_pool` (≤ 90) | пул стабилен (62) за 7 ночей; с 1.18.0 монет на земле нет — узлы после 4 ночей 227–230 при 202 днём | — |
| Audio Pooling | пул звука | IMPLEMENTED | да | P1 | game.gd `audio_players` (8) | — | — |
| Decal Pooling | пул декалей | NOT_APPLICABLE | — | — | — | декалей нет | — |
| Resource Caching | кэш ресурсов | IMPLEMENTED | да | P1 | world.gd `model_cache`, CampConfig | — | — |
| Resource Deduplication | без дублей | IMPLEMENTED | да | P1 | загрузчик Godot | — | — |
| Lazy Loading | загрузка при необходимости | IMPLEMENTED | да | P1 | ресурсы забега в content.pck | — | — |
| Lazy Instantiation | создание при необходимости | IMPLEMENTED | да | P1 | панель F3 строится при первом показе | — | — |
| Memory Budget Management | бюджет памяти | PARTIAL | да | P1 | tools/texture_budget.py (VRAM-сжатие, ADR-0027) и одна сцена лагеря | видеопамять ~180–200 МБ (2.10.0) | — |
| LRU Cache | вытеснение | NOT_APPLICABLE | — | — | — | набор ресурсов ограничен | — |
| Allocation Reduction | меньше выделений | VERIFIED | да | P1 | game.gd `obstacle_hit` без массива `terrain_near`; `World.terrain_near_into` в буфер врага (ADR-0029) | эффект буфера в пределах шума замеров; прежние замеры — `PERFORMANCE_BENCHMARK.md` | содержимое запросов не меняется |
| Node Count Optimization | меньше узлов | IMPLEMENTED | да | P1 | MultiMesh вместо узлов окружения | день: 202 узла | — |
| Scene Lifecycle Management | жизненный цикл сцен | IMPLEMENTED | да | P1 | camp/camp_site.gd | — | — |
| Memory Leak Detection | поиск утечек | VERIFIED | да | P1 | build/check-perf.gd | узлы колеблются, не растут | — |
| Orphan Node Detection | потерянные узлы | VERIFIED | да | P1 | build/check-perf.gd (`get_orphan_node_ids`) | 16 постоянно | — |

## 9. Процессор и стабильность кадров

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Time Slicing | тяжёлое по кадрам | IMPLEMENTED | да | P1 | game.gd `stream` | — | — |
| Frame Budgeting | лимит необязательного | IMPLEMENTED | да | P1 | `STREAM_BEHIND_MENU_MS` 6 мс | — | — |
| Task Scheduling | планирование задач | PARTIAL | да | P2 | `stream_queue` | — | — |
| Priority Task Queue | по важности | PARTIAL | да | P2 | порядок `stream_queue` | — | — |
| Deferred Execution | перенос на потом | IMPLEMENTED | да | P2 | `call_deferred`, загрузка под затемнением | — | — |
| Incremental Processing | частями | IMPLEMENTED | да | P1 | `stream`, прогрев по кадрам | — | — |
| Event-Driven Architecture | события | PARTIAL | да | P2 | сигналы CoopClient | — | — |
| Process Culling | без лишних `_process` | IMPLEMENTED | да | P2 | панель F3 (`set_process` только видимой) | — | — |
| Tick Rate Optimization | своя частота подсистем | IMPLEMENTED | да | P1 | HUD 10 Гц, сеть 15 Гц, поиск отряда 4,5 Гц | — | — |
| Hot Path Optimization | горячие участки | VERIFIED | да | P0 | game.gd, squad.gd, camp_level.gd, crowd_animator.gd | бой 6,3 → 3,2 мс/кадр | — |
| Computation Caching | кэш вычислений | VERIFIED | да | P1 | `cache_targets`, `cache_bounds`, `Enemy.moves/hunts` | — | — |
| Data-Oriented Design | данные для массовой обработки | PARTIAL | да | P2 | `Enemy`, `Projectile` — классы данных | — | — |
| Main Thread Load Reduction | разгрузка главного потока | VERIFIED | да | P0 | см. Hot Path | — | — |
| Threaded Processing | фоновые потоки | UNSUPPORTED | нет (`nothreads`) | — | camp_site.gd использует потоки на десктопе | — | — |
| Frame Spike Prevention | без скачков | VERIFIED | да | P0 | прогрев ресурсов | худший кадр боя 41 → 23 мс | — |
| Frame Pacing | равномерность | IMPLEMENTED | да | P1 | шаг игры раз в отрисованный кадр (`Game._process`) | — | — |
| Fixed Timestep Simulation | стабильная симуляция | PARTIAL | да | P2 | равные шаги ≤ 50 мс (`Game.sim_steps`, 2.4.3: от 20 FPS — один шаг за кадр; было ≤ 1/30 с, при 25 FPS два шага), ограничение 0,1 с | — | при < 10 FPS игра замедляется, а не прыгает |
| Physics Interpolation | плавность между шагами | NOT_APPLICABLE | — | — | — | шаг идёт с каждым кадром | — |

## 10. Частицы и эффекты

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Particle Budget | лимит частиц | IMPLEMENTED | да | P1 | world.gd угли 18 шт.; game.gd эффекты ≤ 90 | — | — |
| Particle Distance Culling | далёкие эффекты | NOT_APPLICABLE | — | — | — | частицы только у костра | — |
| Particle Visibility Culling | невидимые эффекты | IMPLEMENTED | да | P2 | frustum culling | — | — |
| Particle Lifetime Management | время жизни | IMPLEMENTED | да | P2 | game.gd `step_effects` | — | — |
| Effect Priority System | приоритет эффектов | PARTIAL | да | P2 | лимит 90: новые не создаются сверх | — | — |
| Decal Budget | лимит декалей | NOT_APPLICABLE | — | — | — | — | — |
| Effect Update Throttling | реже обновлять | NOT_APPLICABLE | — | — | — | эффекты короткие | — |
| Effect Warmup | прогрев эффектов | VERIFIED | да | P0 | game.gd `warm_up` (трассеры, вспышка, кровь, свечение) | компиляций в игре 0 | — |
| Screen-Space Effect Optimization | полноэкранные эффекты | IMPLEMENTED | да | P2 | только затемнение при улучшении | — | — |
| Effect Lifecycle Management | отключение завершённых | IMPLEMENTED | да | P2 | возврат в пул | — | — |

## 11. Звук

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Audio Voice Budget | лимит голосов | IMPLEMENTED | да | P1 | game.gd 8 голосов | — | при шквале старый звук обрывается |
| Audio Distance Culling | неслышимое не играть | IMPLEMENTED | да | P2 | проверки дистанции у `play_sound` (турели, вой) | — | — |
| Audio Priority System | приоритет звуков | PARTIAL | да | P2 | громкость по типу | — | — |
| Audio Streaming | поток длинных файлов | VERIFIED | да | P1 | `music_manager.gd` (`PLAYBACK_TYPE_STREAM`, ADR-0020), `project.godot` `audio/driver/output_latency.web=150` | музыка OGG ~96 кбит/с декодируется по ходу (на ПК ~0,4 % ядра, ×200 реального времени), без PCM-сэмпла браузера на ~9 МБ; один плеер, два только на переходе 3 с; без звука, при громкости 0 и в скрытой вкладке потоки на паузе. Буфер ворклета 8192 кадров: в браузере блок главного потока 60 / 120 мс — 0 провалов на выходе (при 100 мс блок 120 мс давал провал 2048 сэмплов), 200 мс — провал 1408 сэмплов (~29 мс); `check-music.gd` | музыка стартует/меняется на ~170 мс позже; эффекты (сэмплы браузера) не задерживаются |
| Audio Resource Sharing | общие ресурсы | IMPLEMENTED | да | P2 | game.gd `sounds` | — | — |
| Audio Preloading | загрузка заранее | VERIFIED | да | P0 | game.gd `set_up_audio`, `prime_sounds` | без задержки первого выстрела в браузере | — |
| Audio Occlusion Optimization | препятствия звука | NOT_APPLICABLE | — | — | — | нет окклюзии | — |
| Ambient Audio Zones | зоны фона | PLANNED | да | P3 | — | — | — |
| Audio Update Throttling | реже параметры | NOT_APPLICABLE | — | — | — | 2D-звук | — |

## 12. Интерфейс

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Event-Driven HUD | обновление по изменению | PARTIAL | да | P2 | hud.gd `refresh` по событиям + раз в 0,1 с | шаг `hud` 0,03 мс/кадр | — |
| UI Dirty Flag | только изменившееся | PLANNED | да | P3 | — | выигрыш мал | — |
| UI Update Throttling | реже второстепенное | IMPLEMENTED | да | P2 | game.gd `hud_delay` 0,1 с | — | — |
| UI Visibility Culling | скрытое не обновлять | IMPLEMENTED | да | P2 | start_menu.gd, orbit_camera.gd, game.gd, hud.gd, camp_status.gd | один 3D-вид лагеря, текстура карточки костра 368×120 | карточка костра рисуется в 2D только при изменении значений, переход камеры останавливается при начале забега |
| UI Layout Optimization | раскладка по размеру окна | IMPLEMENTED | да | P3 | start_menu.gd `place_card`, hud.gd `adapt_layout` | — | ширина пунктов нижней навигации определяется содержимым, а при нехватке места пункты переносятся на следующую строку |
| UI Resource Sharing | общий атлас и панели | IMPLEMENTED | да | P2 | ui_icons.gd, interface_style.gd | эмблемы используют существующий атлас | карточки героев и HUD используют те же эмблемы, оранжевые кнопки используют общую текстуру |
| Text Update Optimization | без лишнего форматирования | PLANNED | да | P3 | — | — | — |
| Minimap Optimization | мини-карта | IMPLEMENTED | да | P3 | hud.gd `Radar` | — | с 3.9.0 в обычном HUD карта не создаётся; старый отрисовщик остался в пробнике обнаружения |
| Pause Backdrop | расфокусировка лагеря во время паузы | VERIFIED | да | P3 | hud.gd, shaders/pause_backdrop.gdshader; прогрев — `World.stage_canvas_item` (2.4.4) | первая пауза в браузере: 0 новых программ, худший кадр 41 мс | выборка mip-уровня экранной текстуры работает при открытом «Привале» и его настройках |
| UI Animation Optimization | без лишних анимаций | IMPLEMENTED | да | P3 | — | — | — |
| Independent UI Resolution | чёткий интерфейс | VERIFIED | да | P1 | 3D-масштаб не трогает 2D (quality.gd) | HUD в полном разрешении на всех уровнях | — |

## 13. Браузерная версия

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Compatibility Renderer Optimization | настройки под WebGL 2 | IMPLEMENTED | да | P0 | project.godot `gl_compatibility` | — | — |
| WASM Memory Management | память WASM; панель `?perf=1` показывает кучу WASM (2.4.4, `campZHeapBytes`) | PARTIAL | да | P1 | одна сцена лагеря, бюджет текстур | RAM 70–81 МБ (десктоп) | — |
| WebAssembly Initialization Optimization | быстрый старт | IMPLEMENTED | да | P1 | tools/pack_web.py, web_shell.html (меню раньше контента) | — | — |
| Asset Compression | сжатие ресурсов | IMPLEMENTED | да | P1 | lossy WebP текстуры, gzip-файлы | WASM 39,5 → 10,1 МБ | — |
| Brotli Compression | Brotli | UNSUPPORTED | — | P3 | — | GitHub Pages не даёт заголовков | — |
| Gzip Compression | gzip | IMPLEMENTED | да | P1 | tools/pack_web.py + `DecompressionStream` | — | — |
| Browser Asset Caching | кэш браузера | IMPLEMENTED | да | P1 | имена с хешем `?v=` | — | — |
| Service Worker Caching | кэш через SW | IMPLEMENTED | да | P2 | штатный воркер Godot, адаптирован в `tools/pack_web.py` (ADR-0040): HTML/манифест network-first, хэши cache-first, WASM/PCK — Cache Storage страницы; PWA устанавливаема | — | — |
| Version-Based Cache Invalidation | обновление изменённого | IMPLEMENTED | да | P1 | `version.json` (no-store), хеши файлов | — | — |
| Incremental Asset Download | поэтапная загрузка | VERIFIED | да | P1 | index → menu → content | меню до загрузки контента | — |
| Resource Bundle Splitting | пакеты | IMPLEMENTED | да | P1 | 3 пакета | 0,8 / 16,8 / 29,3 МБ | — |
| Critical Asset Prioritization | важное первым | IMPLEMENTED | да | P1 | `menu.pck` первым | — | — |
| Network Request Optimization | без лишних запросов | IMPLEMENTED | да | P2 | Cache Storage | — | — |
| CDN Asset Delivery | CDN | IMPLEMENTED | да | P3 | GitHub Pages (CDN Fastly) | — | — |
| Device Pixel Ratio Management | без избыточного разрешения | VERIFIED | да | P1 | perf/quality.gd `density_cap` | холст = CSS × DPR (проверено), 3D ≤ 1,6 DPR | на телефоне 3D мягче нативного |
| WebGL Context Recovery | потеря контекста | PLANNED | да | P2 | — | — | — |
| Page Visibility Handling | пауза при сворачивании | IMPLEMENTED | да | P1 | game.gd `NOTIFICATION_APPLICATION_FOCUS_OUT` → пауза; rAF браузера останавливает кадры | — | — |
| Background Tab Throttling | фоновые вкладки | IMPLEMENTED | да | P2 | шаг игры ограничен 0,1 с | — | — |
| Web Thread Compatibility | один поток | IMPLEMENTED | да | P0 | экспорт `nothreads`, синхронная загрузка учтена | — | многопоточный вариант не собирается |
| Mobile Thermal Management | нагрев телефонов | PARTIAL | да | P2 | авто-качество снижает уровень при долгих медленных кадрах | — | — |

## 14. Предварительная подготовка

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Shader Precompilation | компиляция заранее | UNSUPPORTED | нет | — | — | WebGL компилирует при использовании | — |
| Shader Warmup | прогрев материалов | VERIFIED | да | P0 | world.gd `begin_warm_up/draw_stage`, `stage_canvas` | компиляций в игре 0; веб 2.4.2: подсказка HUD, меню палатки, ночь — 0 программ (было 12 / 12 / 10) | дольше загрузка за меню; полный прогрев всех состояний солнца отвергнут (333 программы, ~40 с фризов) |
| Material Warmup | основные материалы | VERIFIED | да | P0 | то же | — | — |
| Scene Preloading | сцены заранее | VERIFIED | да | P0 | camp/camp_site.gd | одна сцена лагеря за меню | — |
| Texture Preloading | текстуры заранее | VERIFIED | да | P0 | модель 2-го уровня на сцене прогрева | — | — |
| Object Pool Warmup | пулы заранее | PARTIAL | да | P2 | пулы растут по ходу | `probe-night-nodes.gd` (2.4.4): после первой ночи +290 узлов, после второй +0 — пулы ограничены, утечки нет | заранее не заполняются (память за меню) |
| Navigation Warmup | навигация заранее | IMPLEMENTED | да | P2 | squad.gd `update_navigation` при смене построек | — | — |
| Physics Warmup | физика заранее | NOT_APPLICABLE | — | — | — | — | — |
| First-Use Stall Prevention | без фризов первого действия | VERIFIED | да | P0 | прогрев, `prime_sounds`, `Game.stream` (`menus`, `music`) | старт, стройка, ночь, зомби, выстрел, перезарядка — 0 компиляций; веб 2.4.2: ночь 174 → 49 мс, первая подсказка 208 → 42 мс, меню палатки 1394 → 42 мс | музыка дня и ночи грузится за меню; герои соигроков комнаты — тоже за меню (`hero:<id>`, 2.4.3; GLB героя ~24 мс на десктопе), друг, вошедший посреди забега, грузится при входе |
| Loading Screen Task Scheduler | работа за экраном загрузки | IMPLEMENTED | да | P1 | game.gd `stream`, `stream_progress` (реальная доля) | — | — |

## 15. Адаптивная производительность

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Adaptive Quality System | авто-подстройка | VERIFIED | да | P1 | perf/quality.gd `observe/step/device_level` | check-perf: P95 вместо среднего, понижение и сразу при P95 > 50 мс, повышение при vsync 60 Гц, мгновенная блокировка после сорванного повышения, «низкая» держит 30 FPS, старт по GPU/ядрам/памяти, сохранённый уровень (2.4.1) | смена уровня даёт кадр прогрева теней: 0,75 с после неё не оцениваются; в бою (ночь) тени не переключаются, отложенная смена применяется после боя (`set_fight`, 2.4.2; веб: 0 программ за ночь при работе авто) |
| Device Benchmark | оценка устройства | PARTIAL | да | P2 | авто по первым окнам кадров в игре | — | — |
| Hardware Capability Detection | возможности устройства | IMPLEMENTED | да | P1 | quality.gd `start_level` (сенсор, mobile), `screen_density` | — | — |
| Automatic Graphics Presets | автопрофиль | IMPLEMENTED | да | P1 | quality.gd | — | — |
| Potato Mode | минимальный режим | VERIFIED | да | P1 | уровень «минимальная» | ночь GPU 3,20 → 1,89 мс | мягкая картинка |
| Dynamic Frame Budget | бюджет по ситуации | PARTIAL | да | P2 | бюджет загрузки 6/50 мс (за меню / при ожидании) | — | — |
| Adaptive View Distance | дальность видимости | DEFERRED | да | P3 | — | меняет вид (туман) — только по решению | — |
| Adaptive Shadow Quality | качество теней | VERIFIED | да | P1 | quality.gd | тени = 55% примитивов | — |
| Adaptive Effect Density | плотность эффектов | NOT_APPLICABLE | — | — | — | эффекты дешёвые | — |
| Adaptive Simulation Frequency | частота вычислений | VERIFIED | да | P1 | частота анимаций толпы по уровню | — | игровая симуляция не меняется намеренно |
| Ночной свет и частицы по качеству | `Quality.PRESETS` `night_lamps` 8/2/1/0, `lantern`, `fire_particles` 1/1/0,6/0,4; костёр и налобный фонарь всегда (2.4.3) | IMPLEMENTED | да | P2 | `perf/quality.gd`, world.gd `set_night_lights`, `set_fire_particles`; `check-perf.gd`, `check-camp-levels.gd` | `profile-stats --camp=2 --lod=full` A/B, «низкая», ночь: GPU 1,29–1,30 мс в обоих вариантах; браузер P95 27,8 → 27,9 мс — выигрыш не подтверждён на Iris Xe | на «низкой» и «минимальной» лагерь ночью темнее; новых вариантов шейдеров нет |
| Плотность травы и цветов | `Quality.PRESETS.decor_density` 1/0,8/0,55/0,35 через `MultiMesh.visible_instance_count` по перемешанному порядку (2.4.3) | IMPLEMENTED | да | P2 | world.gd `batch_props`, `set_decor_density`; `check-perf.gd` | примитивы ночью ±0,5%, GPU без изменений на Iris Xe; телефон не замерен | реже трава на низких уровнях; смена мгновенная, без пересборки и компиляции |
| FPS Target Management | целевая частота | IMPLEMENTED | да | P1 | quality.gd `SLOW_MS` 22 (~45 FPS), `FAST_MS` 12,5; `PRESETS.fps_cap` 62 на сенсорных устройствах в вебе (2.4.2) | на телефоне не замерено | десктоп — по vsync |
| Quality Hysteresis | без метаний | VERIFIED | да | P1 | quality.gd `DROPS_TO_LOCK`, `ceiling` | check-perf | — |
| Performance Recovery | возврат качества | VERIFIED | да | P1 | quality.gd `RAISE_AFTER` 30 с | check-perf | при vsync 60 Гц подъёма не бывает (кадр не < 12,5 мс) |
| Persistent Graphics Settings | сохранение выбора | IMPLEMENTED | да | P1 | game.gd `save_options` (`options/quality`) | — | — |

## 16. Профилирование и диагностика

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| CPU Profiling | процессор | IMPLEMENTED | да | P0 | build/profile-tick.gd, profile-bench.gd | — | — |
| GPU Profiling | видеокарта | IMPLEMENTED | да | P1 | build/profile-stats.gd (`viewport_get_measured_render_time_gpu`) | — | — |
| Memory Profiling | память | IMPLEMENTED | да | P1 | profile-stats.gd, панель F3 | — | — |
| Frame Time Monitoring | время кадра | IMPLEMENTED | да | P0 | панель F3, profile-stats.gd | — | — |
| Draw Call Monitoring | вызовы отрисовки | IMPLEMENTED | да | P1 | то же | — | — |
| Triangle Count Monitoring | треугольники | IMPLEMENTED | да | P1 | то же (`RENDER_TOTAL_PRIMITIVES_IN_FRAME`) | — | — |
| Node Count Monitoring | узлы | IMPLEMENTED | да | P1 | то же, check-perf.gd | — | — |
| Physics Body Monitoring | физические тела | NOT_APPLICABLE | — | — | — | тел нет | — |
| AI Performance Monitoring | ИИ | IMPLEMENTED | да | P1 | profile-tick.gd (шаги по отдельности) | — | — |
| Animation Performance Monitoring | анимации | PARTIAL | да | P2 | profile-bench.gd (`anim.move`) | — | — |
| Resource Loading Profiling | загрузка | IMPLEMENTED | да | P1 | profile-camp.gd, хук в браузере | — | — |
| Long Frame Detection | длинные кадры | IMPLEMENTED | да | P0 | profile-freezes.gd | — | — |
| Stutter Detection | фризы | IMPLEMENTED | да | P0 | profile-freezes.gd, rAF-монитор в браузере | — | — |
| Performance Regression Testing | регрессии | IMPLEMENTED | да | P1 | build/check-perf.gd (бюджеты CPU) | — | пороги щедрые (×3) |
| Stress Testing | нагрузка | IMPLEMENTED | да | P1 | profile-tick.gd (ночь 9, быстрые спавны) | — | — |
| Performance Telemetry | сбор показателей | DEFERRED | да | P3 | — | нужен сервер и согласие игроков | — |
| Percentile Frame Time Analysis | P95/P99 | IMPLEMENTED | да | P1 | profile-stats.gd, панель F3 | — | — |
| 1% Low FPS Monitoring | 1% low | IMPLEMENTED | да | P1 | то же | — | — |
| Browser Performance Testing | замер в браузере | IMPLEMENTED | да | P0 | `?perf=1`, хук WebGL/rAF (WEB_OPTIMIZATION.md) | — | — |
| Performance Debug Overlay | панель | IMPLEMENTED | да | P1 | scripts/perf/perf_overlay.gd | — | — |

## 17. Подготовка к мультиплееру

| Технология | Назначение | Статус | WASM | P | Файлы | Замеры | Побочные эффекты |
|---|---|---|---|---|---|---|---|
| Simulation and Rendering Separation | логика отдельно от вида | PARTIAL | да | P2 | `Enemy`/`Projectile` — данные, узлы — вид; `CampAuthority` | — | — |
| Interest Management | что актуально игроку | PLANNED | да | P3 | сервер | — | — |
| Area of Interest | пространственный фильтр | PLANNED | да | P3 | сервер | — | — |
| Authoritative State Separation | авторитетное состояние | PLANNED | да | P2 | — | — | игровой мир клиента пока локальный |
| Entity State Serialization | сериализация | PARTIAL | да | P2 | scripts/net/remote_players.gd (27 байт состояния) | — | — |
| Snapshot Interpolation | плавность снимков | IMPLEMENTED | да | P2 | remote_players.gd (`FOLLOW`, `EXTRAPOLATE`) | — | — |
| Сглаживание сетевых зомби (3.11.0) | Скорость по двум снимкам хоста и их интервалу; прогноз до 150 мс, коррекция до 20 м/с | IMPLEMENTED | да | P1 | `scripts/net/coop_world.gd` | `check-coop-zombie-motion.gd`: пропуск снимка, ограничение шага и прогноза | Формат и частота снимков не меняются; при большой задержке видимая позиция догоняет постепенно. A/B в браузере не проводился. |
| Частота снимков мира (3.11.3) | Перенос остатка кадра без догоняющих пакетов после зависания | VERIFIED | да | P1 | `scripts/net/coop_world.gd` | `check-coop-snapshot-cadence.gd`; два клиента через Cloudflare, 60 FPS: 8,57 → 10,00 Гц днём и ночью, без разрывов последовательности | P95 интервала ночью 133,1 → 106,8 мс; медианный RTT между игроками остался около 300 мс. |
| Гибридный транспорт (3.12.0) | Движение и снимки через WebRTC; резерв через тот же Relay | VERIFIED | да | P1 | `scripts/net/hybrid_transport.gd` | Edge WASM, три клиента: прямое соединение, MIXED, резерв после закрытия канала за 0,51 с без смены комнаты, повторный переход на P2P | Локальные медианы 14,1 и 14,2 мс; проверка на разных провайдерах не проводилась. |
| Client-Side Visual Optimization | графика каждого клиента своя | IMPLEMENTED | да | P1 | quality.gd не влияет на правила | check-perf | — |
| Network-Ready Entity Lifecycle | жизненный цикл с учётом сети | PARTIAL | да | P2 | CoopClient, RemotePlayers | — | — |

Шкала выносливости (1.30.1): обновляется в общем цикле HUD только при активном отображении ниже 100%. Убраны 3D-узел героя, обновление позиции относительно головы и ветка шейдера. Используется одна существующая текстура молнии. Статус IMPLEMENTED, отдельный замер GPU не проводился.

## Обнаружение противников (1.26.0)

| Технология | Статус | WASM | Файлы | Проверка |
|---|---|---|---|---|
| Знания наблюдателя и память карты | IMPLEMENTED | да | scripts/detection/ | check-detection, общий renderer двух размеров |
| Пространственный отбор, FOV до проверки препятствий, бюджет кадра | VERIFIED (CPU headless) | да | enemy_detection.gd; Game.separation_grid / obstacle_hit | 170 врагов: отдельный модуль P95 0,824 мс, P99 1,114 мс; до 8 запросов за кадр |
| Пул данных маркеров, отрисовка без UI-узлов на маркер | VERIFIED (CPU headless) | да | enemy_detection.gd; map_markers.gd | 192 записи, 1778 → 1778 узлов в фазовом пробнике |

Параметры обнаружения являются игровыми правилами и не меняются с Quality. Архитектура — ENEMY_DETECTION.md и ADR-0008. Новые 3D-материалы и эффекты не добавлены; используется существующая 2D-карта. Отдельный замер GPU для маркеров не проводился.

Итоговая WebGL-проверка 1.26.0: **VERIFIED** для бюджетов обнаружения, отсутствия роста узлов и пакетной отрисовки. Edge, 170 врагов / 60 известных: обнаружение P95 1,0–1,1 мс, P99 1,5–1,8 мс; draw calls прежнего радара 611–614 → 442. Узлы стабильны 1783 → 1783 в диагностическом пробнике, пул 192. Общий P95 стресс-кадра 48,8–52,7 мс; бюджет 30 FPS при 170 моделях ещё не достигнут. Подробности и ограничения — PERFORMANCE_BENCHMARK.md.

## Способности персонажей (1.28.0)

| Технология | Статус | WASM | Файлы | Проверка |
|---|---|---|---|---|
| Параметры уровня в кэше и XP от игровых событий | IMPLEMENTED | да | `hero_ability.gd`, `ability_config.gd`, `game.gd` | `check-abilities` проверяет все уровни и источники XP. Лечение перебирает только текущий отряд по запросу |
| Реальные часы эффектов и отката, пакетная запись XP | IMPLEMENTED | да | `hero_ability.gd`, `game.gd` | Один объект на забег, без Timer-узлов и загрузки ресурсов во время эффекта. `check-abilities` проверяет прерывание при смерти и сохранение |
| Бюджет симуляции и жизненный цикл узлов | VERIFIED (CPU headless) | да | `check-perf.gd` | 90 врагов: шаг 3,5 мс, поиск цели 0,2 мс. После четырёх ночей 284 / 285 / 286 / 287 узлов при 259 днём, число сирот стабильно |

## Боевой HUD (1.29.0)

| Технология | Статус | WASM | Файлы | Проверка |
|---|---|---|---|---|
| Переиспользование растровых иконок | IMPLEMENTED | да | `combat_hud_art.gd`, `hud_combat_icons.png` | Восемь спрайтов в общем RGBA-атласе 256×128 (128 КиБ без сжатия), одни и те же регионы для ПК и сенсорного интерфейса |
| Серия от событий личных добиваний | IMPLEMENTED | да | `game.gd`, `hud.gd` | Два поля состояния в существующем игровом шаге. Индикатор скрыт вне серии и обновляется в обычном цикле HUD. Источник, повторное попадание в погибшего, паузу, истечение и компоновку проверяет `check-combat-hud.gd` |

В 1.29.1 правая панель на ПК масштабируется по ширине блока здоровья и брони. Индикатор серии и сенсорная панель уменьшены в существующих точках компоновки.

В 1.30.0 компактная и подробная панели способности отрисовываются одним `Control` в `ability_panel.gd`. Эффекты форматируются при смене класса или уровня. В компактном виде отрисовка обновляется при смене значения таймера, а раскрытая панель обновляется при изменении класса, уровня или XP. Плашки используют существующий шрифт и атлас иконок.

## Походки зомби (1.31.0)

`CrowdAnimator` выбирает походку при появлении врага с учётом его скорости. В подходящем диапазоне темпа используется выбранный клип. Ссылки на общие клипы берутся из библиотек, уже загружаемых в меню. Количество аниматоров, скелетов и проходов рендера сохраняется. `check-enemies.gd` проверяет разнообразие при обычной скорости каждого типа и возврат к той же походке после удара.

**VERIFIED (Godot Compatibility)**: ночная выборка с 17 врагами дала P95 / P99 2,9 / 3,5 мс до и 3,0 / 3,6 мс после. В обоих прогонах — 422 узла и в среднем 145 вызовов отрисовки. Условия и остальные счётчики — в [PERFORMANCE_BENCHMARK.md](PERFORMANCE_BENCHMARK.md).

## Ползущие зомби (1.32.0)

Два профиля используют существующие модели, клипы и общий путь `CrowdAnimator`. Ползуны занимают часть обычной волны при том же лимите врагов. Старые и новые профили Scary Zombie загружаются из одной записи в очереди меню. Попадания и видимость используют высоту существующего цилиндра. `check-enemies.gd` проверяет появление в волнах, разницу скоростей, низкую позу, попадания, укус и смерть.

**VERIFIED (Godot Compatibility)**: на 17 врагах средние вызовы отрисовки (145), узлы (422) и RAM (79,8 МБ) совпали. Замер времени кадра и условия — в [PERFORMANCE_BENCHMARK.md](PERFORMANCE_BENCHMARK.md).

## Станции на карте (1.33.0)

Медстанция и электростанция входят в статичное окружение. `World` рисует их через существующие MultiMesh-группы и прогревает с остальным пейзажем. Коллизии находятся в существующей сетке. `check-crowd.gd` проверяет обход обоих зданий зомби, перекрытие линии выстрела и свободную дорогу. Два игровых GLB занимают 1,77 МБ вместо 174,87 МБ у пользовательских исходников, лёгкие копии — 1,25 МБ суммарно. Разрешение цвета 1024×1024, нормалей и металличности с шероховатостью — 512×512.

**VERIFIED (Godot Compatibility)**: в дневном замере +4 узла, в среднем +2 вызова отрисовки, P95 / P99 2,6 / 3,1 → 2,5 / 3,2 мс, VRAM 344,7 → 365,8 МБ. Условия и ночная выборка — в [PERFORMANCE_BENCHMARK.md](PERFORMANCE_BENCHMARK.md).

В 1.33.1 стены, стойки и крупное оборудование станций представлены прямоугольными секциями в существующей сетке препятствий. Длинные стены разбиты на секции до 2,8 м, чтобы лучи, перемещение и сетка отряда находили их по прежним радиусам поиска. Зомби выбирают направление вдоль такой стены при срабатывании существующего обхода. `check-crowd.gd` проверяет вход игрока, бойца и зомби, выход игрока, попадания в стены и оборудование и выстрел через вход.

## Скелеты охраны и маршруты преследования

Модели охраны используют общий набор клипов и существующий прогрев. Хват вычисляется при экипировке. Сетка отряда переиспользуется для обхода зданий с общим ограничением частоты. Сценарии и пределы описаны в [ADR 0014](adr/0014-survivor-rigs-and-pursuit.md).

## Сюжетные вступления (2.5.0)

| Технология | Статус | WASM | Файлы | Проверка |
|---|---|---|---|---|
| Отдельный необязательный пакет `story.pck` | VERIFIED | да | `build_web.py`, `pack_web.py`, `content_pack.gd` | 12,5 МБ, грузится последним и не входит в прогресс «Начать игру»; кадры, голоса и `story.ogg` только в нём, в `index.pck` — `story.json` (несколько КБ). |
| Кадры как WebP «keep», декодирование по одному с опережением, не больше трёх текстур | VERIFIED | да | `story_player.gd` | Edge, 1280×720, `?perf=1`, Лесник, через три смены кадров: 144 FPS, 1% low 144, P99 6,9 мс, max 6,9 мс; видеопамять 201 МБ против 179 МБ в меню, после пропуска 188 МБ (кадры отпущены). `check-intro`: ≤ 3 текстур, на титре 0. |
| 3D не рисуется под историей | IMPLEMENTED | да | `start_menu.gd` | `Viewport.disable_3d`, пока история закрывает экран и игра загружена (во время прогрева 3D рисуется, чтобы шейдеры компилировались). |
| Сжатое аудио | IMPLEMENTED | да | `build_story.py` | `story.ogg` 292 КБ (~86 кбит/с, цикл 27,1 с); 121 фраза озвучки, 1,8 МБ, моно 16 кГц ~35 кбит/с. |

2.6.0: восемь историй, `story.pck` 16,8 МБ (кадры 13 МБ, голоса edge-tts 167 фраз 2,88 МБ вместо 1,86 МБ OneCore — 24 кГц и заголовки Vorbis ~4 КБ на файл, музыка 0,29 МБ). Edge, `?perf=1`, Тяжеловес, через три смены кадров: 142 FPS, 1% low 109, P99 7,6 мс, max 12,5 мс (декодирование кадра в бюджете 16,67 мс), видеопамять 182 МБ.

Не замерено: телефон, слабый ноутбук, задержка единичного декодирования WebP 1670×941 в Chrome.

## Кооперативный транспорт

| Технология | Статус | WASM | Файлы | Проверка |
|---|---|---|---|---|
| Бинарный транспорт Universal Relay | IMPLEMENTED | да | `coop_client.gd`, `relay_wire.gd` | Один WebSocket на участника. Игровое состояние отправляется с прежней частотой. До 128 входящих кадров за кадр игры, без GPU-ресурсов и внешних библиотек. Публичный каталог запрашивается только при открытии и действии игрока. Страница до 12 комнат. |
