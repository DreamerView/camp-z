import bpy, math
from mathutils import Euler
from pathlib import Path
ROOT = Path(bpy.data.filepath).parent.parent
bpy.ops.object.select_all(action="DESELECT")
for screen in bpy.data.screens:
    for area in screen.areas:
        if area.type != "VIEW_3D":
            continue
        view = area.spaces.active
        view.shading.color_type = "VERTEX"
        view.shading.show_cavity = True
        view.overlay.show_floor = False
        view.overlay.show_axis_x = False
        view.overlay.show_axis_y = False
        view.region_3d.view_distance = 23
        view.region_3d.view_location = (0, -6.0, 0.65)
        view.region_3d.view_rotation = Euler((math.radians(42), 0, math.radians(11))).to_quaternion()
        view.region_3d.view_perspective = "ORTHO"
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT / "tools" / "Camp Z Model Library.blend"), compress=True)

