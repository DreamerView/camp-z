# Иконка выносливости

Файл `godot/assets/ui/stamina_lightning.png` создан встроенным ImageGen по референсу пользователя, с прозрачным фоном. Исходный результат генерации сохранён без изменения.

Prompt:

Create only the yellow lightning bolt pictogram shown at the left end of the stamina gauge in the reference. Match its angular slanted silhouette exactly: narrow tall sharp zigzag bolt, bright golden yellow #ffdb19, clean flat solid fill, no outline, no shadow. Center one isolated icon filling 75% of a square transparent canvas. No gauge, no text, no character, no scenery, no frame. This is a game UI icon.

Проверка 1.25.3: нативный Compatibility-рендер, 1600×900. Скриншоты 85%, 40%, 100% в `godot/build/qa/stamina-world-*.png`. Проверены кость головы, экранный центр (расхождение менее пикселя), скрытие и остановка отслеживания при полном восстановлении. Визуальная сверка выполнена по референсу. Браузерная визуальная сверка отдельно не выполнялась.

## Иконки HUD, 1.25.5

Встроенный ImageGen, прозрачный фон. Файлы `godot/assets/ui/hud_health_icon.png` и `godot/assets/ui/hud_armor_icon.png`. Для малых размеров включены mipmaps без изменения исходных PNG.

Prompt health: Game HUD icon, one solid warm ivory heart silhouette, simple clean symmetrical recognizable health symbol, crisp smooth edges, flat monochrome #fff6e8, centered filling 75 percent of square transparent canvas. No text, no background, no outline, no shadow, no frame, no other objects.

Prompt armor: Game HUD icon, one solid warm ivory ballistic protective vest silhouette viewed straight from front. Simple clean compact torso armor with shoulder straps, neck opening and small central plate. Crisp smooth edges, flat monochrome #fff6e8, centered filling 75 percent of square transparent canvas. No person, no text, no background, no shadow, no frame, no other objects.
