# Документация CAMP-Z

Открывать только то, что относится к задаче.

| Документ | Когда читать |
|---|---|
| [PERFORMANCE_POLICY.md](PERFORMANCE_POLICY.md) | всегда перед изменением игры: обязательные правила производительности (единый источник) |
| [PERFORMANCE_ARCHITECTURE.md](PERFORMANCE_ARCHITECTURE.md) | новая сущность, эффект, ресурс — к какой системе подключать |
| [OPTIMIZATION_REGISTRY.md](OPTIMIZATION_REGISTRY.md) | статус конкретной технологии оптимизации; обновлять после изменений |
| [PERFORMANCE_BENCHMARK.md](PERFORMANCE_BENCHMARK.md) | замеры до/после, условия, команды |
| [PERFORMANCE_AUDIT.md](PERFORMANCE_AUDIT.md) | исходный аудит и найденные узкие места |
| [OPTIMIZATION_PLAN.md](OPTIMIZATION_PLAN.md) | что сделано, что отклонено, что дальше |
| [ENEMY_DETECTION.md](ENEMY_DETECTION.md) | знания игрока, состояния маркеров, события нападения и шум |
| [WEB_OPTIMIZATION.md](WEB_OPTIMIZATION.md) | экспорт, загрузка, кэш, ограничения WASM, телефоны |
| [BACKLOG.md](BACKLOG.md) | что осталось сделать: проверка на устройствах, своя сборка WASM, документация, отложенные задачи |
| [WEB_FIRST_AUDIT.md](WEB_FIRST_AUDIT.md) | аудит 2.4.1 на соответствие Web First: нарушения с приоритетами P0–P3, замеры, что уже соответствует |
| [adr/](adr/) | принятые архитектурные решения |
| [../godot/README.md](../godot/README.md) | устройство игры |
| [../godot/CHANGELOG.md](../godot/CHANGELOG.md) | история версий |

## ADR

| № | Решение |
|---|---|
| [0001](adr/0001-central-quality-system.md) | центральная система качества графики |
| [0002](adr/0002-no-scenery-chunking.md) | окружение без чанков (отклонено замером) |
| [0003](adr/0003-texture-vram-compression-deferred.md) | сжатие текстур в видеопамяти — по решению владельца |
| [0004](adr/0004-camp-preload-one-ahead.md) | уровень лагеря заранее, один вперёд |
| [0005](adr/0005-nearest-first-target-search.md) | поиск цели «ближний сначала» |
| [0006](adr/0006-shader-warm-up-stage.md) | сцена прогрева шейдеров |
| [0007](adr/0007-bounded-arena-no-streaming.md) | одна арена без стриминга мира |
| [0008](adr/0008-observer-enemy-knowledge.md) | локальные знания игрока и маркеры противников |
| [0009](adr/0009-hero-abilities.md) | способности классов, время и сохранение |
| [0010](adr/0010-residence-surfaces.md) | лестницы, полы и проёмы домов |
| [0011](adr/0011-settlement.md) | поселение, грунтовые дороги и расширение арены |
| [0012](adr/0012-fixed-camp-recruitment.md) | первый лагерь и вербовка бойцов в домах |
| [0013](adr/0013-daytime-survivors.md) | дневной найм и охрана поселения |
| [0014](adr/0014-survivor-rigs-and-pursuit.md) | скелеты охраны, крепление оружия и обход зданий |
| [0015](adr/0015-modular-camp.md) | модульный лагерь: одна сцена (стадии заменены ADR-0016) |
| [0016](adr/0016-independent-camp-structures.md) | пять независимых построек, охрана лагеря, одна валюта |
| [0017](adr/0017-forest-camp-far-from-town.md) | лагерь в лесу далеко от города, лес участками, мир 240 × 480 м без стриминга |
| [0018](adr/0018-camp-levels.md) | уровни лагеря (территория, частокол, зоны, персонал) поверх независимых построек |
| [0019](adr/0019-camp-only-arena-and-light-models.md) | только лагерь: компактная арена без города, лес одним пакетом, облегчённые модели и текстуры |
| [0020](adr/0020-background-music.md) | фоновая музыка: autoload `MusicManager`, кроссфейд, шина `Music`, треки по пакам |
| [0021](adr/0021-web-frame-commit-without-gpu-sync.md) | вывод кадра в вебе без синхронного `getParameter`: причина ночных тормозов в Chrome/D3D11 |
| [0022](adr/0022-hero-intro-stories.md) | сюжетные вступления героев: motion comic по `story.json`, `StoryPlayer`, пакет `story.pck`, офлайн-озвучка |
| [0023](adr/0023-military-outpost.md) | уровень лагеря 3 «Военный аванпост»: металлический забор, вышки с часовыми, казарма, мастерская, оптимизация моделей |
| [0024](adr/0024-dev-mode.md) | dev-режим (`?dev=1`, `Ctrl+Shift+D`): бесконечные деньги, лагерь и здоровье, состояние в памяти, сохранение не трогается |
