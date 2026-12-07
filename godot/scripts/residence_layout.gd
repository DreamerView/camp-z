extends RefCounted
## Local measurements from the supplied buildings before their uniform door scale.
## Walls use [footprint, top, optional bottom]. Floors use [footprint, top, optional bottom].
## Stairs use [footprint, height at the near edge, height at the far edge, uphill axis].

const ROAD_MARGIN := Vector2(20.0, 20.0)

const HOUSES := [
	# North side of the main street, with the lodge behind the camp.
	["house", Vector2(-44.0, -7.0), -0.12, Vector2(6.67, 9.5), 5.11],
	["house_1", Vector2(-27.5, -7.3), PI * 0.5 - 0.04, Vector2(7.65, 9.5), 6.35],
	["house_2", Vector2(-8.5, -13.0), -0.11, Vector2(8.48, 9.5), 5.72],
	["house_3", Vector2(17.0, -12.5), 0.04, Vector2(8.86, 9.5), 5.59],
	# South row, facing the camp and the cottages across the street.
	["house_4", Vector2(-38.2, 23.7), PI - 0.14, Vector2(6.19, 9.5), 6.63],
	["house_5", Vector2(-20.6, 23.1), -PI * 0.5 + 0.06, Vector2(4.42, 9.5), 3.87],
	["house_6", Vector2(-1.6, 26.4), PI * 0.5 - 0.06, Vector2(5.66, 9.5), 6.52],
]
# Standing spots off the entry line, and the enclosed room beyond each porch or threshold.
const RECRUIT_SPOTS := {
	"house": [Vector2(1.58, 1.27), Vector2(-1.57, 1.52)],
	"house_1": [Vector2(0.15, -0.55), Vector2(0.95, 2.72)],
	"house_2": [Vector2(1.45, -1.85), Vector2(-2.50, -1.21)],
	"house_3": [Vector2(-2.20, -2.55), Vector2(3.30, -2.00)],
	"house_4": [Vector2(0.57, -1.03), Vector2(0.52, -1.58)],
	"house_5": [Vector2(-0.45, -2.52), Vector2(0.22, -0.25)],
	"house_6": [Vector2(-1.52, -0.78), Vector2(-1.05, 3.12)],
}
const RECRUIT_ROOMS := {
	"house": Rect2(-2.41, -0.65, 4.81, 3.33),
	"house_1": Rect2(-1.91, -1.10, 3.44, 4.78),
	"house_2": Rect2(-3.41, -3.75, 5.73, 5.71),
	"house_3": Rect2(-4.09, -4.21, 8.04, 5.23),
	"house_4": Rect2(-1.33, -3.43, 2.57, 4.77),
	"house_5": Rect2(-0.94, -4.43, 2.55, 8.65),
	"house_6": Rect2(-2.53, -2.31, 3.22, 6.68),
}
# Straight walkable segments from the waiting room to the exterior side of its doorway.
const RECRUIT_EXITS := {
	"house": [Vector2(0.32, 2.42), Vector2(0.33, 3.72), Vector2(0.52, 5.15)],
	"house_1": [Vector2(-1.48, 2.02), Vector2(-4.30, 2.02)],
	"house_2": [Vector2(-0.72, 1.69), Vector2(-0.70, 3.11), Vector2(-0.65, 4.95)],
	"house_3": [Vector2(1.36, 0.56), Vector2(1.36, 3.42)],
	"house_4": [Vector2(-0.70, 1.02), Vector2(-0.70, 2.24), Vector2(0, 2.78), Vector2(0, 5.13)],
	"house_5": [Vector2(-0.34, 3.38), Vector2(-2.62, 3.37)],
	"house_6": [Vector2(0.05, 1.40), Vector2(1.38, 1.40), Vector2(3.31, 1.40)],
}
const POLICE := ["police_station", Vector2(59.8, -11.2), -PI * 0.5, Vector2(13.2, 11.4), 4.5]
const STATIONS := [
	["med_station", Vector2(36.0, -10.2), -PI * 0.5 - 0.08, Vector2(7.09, 8.0), 3.30],
	["electro_station", Vector2(90.0, 45.0), PI * 0.5, Vector2(21.2, 19.0), 11.05],
	POLICE,
]

const SCALES := {
	"house": 1.23, "house_1": 1.42, "house_2": 1.35, "house_3": 1.18,
	"house_4": 1.13, "house_5": 1.18, "house_6": 1.46, "police_station": 1.70,
	"med_station": 1.98, "electro_station": 1.46,
}

# Half-width in metres followed by the centre line. The three rows meet at the camp forecourt and civic yard.
const STREETS := [
	[2.40, [Vector2(-142, 29), Vector2(-97, 22), Vector2(-76, 17), Vector2(-55, 13.3), Vector2(-43, 11.8),
		Vector2(-23, 10.1), Vector2(-7, 9.6), Vector2(7, 9.4), Vector2(24, 8.7), Vector2(47, 8.7),
		Vector2(62, 6.2), Vector2(79, 0.0), Vector2(99, -3.4), Vector2(142, -5.5)]],
	[1.65, [Vector2(-55, 13.3), Vector2(-56.5, 3.0), Vector2(-56.5, -13.0), Vector2(-51, -30), Vector2(-42, -46), Vector2(-36, -54)]],
	[1.75, [Vector2(47, 8.7), Vector2(47, 2.0), Vector2(47.3, -12.0), Vector2(47.5, -25.0), Vector2(55.0, -40.0), Vector2(65.0, -50.0)]],
	[1.83, [Vector2(24, 8.7), Vector2(23.5, 20), Vector2(21, 31), Vector2(22, 43), Vector2(28, 60), Vector2(32, 90)]],
	[1.45, [Vector2(21, 31), Vector2(8, 36.5), Vector2(-14, 38.5), Vector2(-43, 40), Vector2(-62, 43), Vector2(-76, 49)]],
	[1.60, [Vector2(21, 31), Vector2(38, 32), Vector2(50, 26), Vector2(55.0, 17.0), Vector2(63, 12.5), Vector2(68.4, 3.9)]],
	[1.85, [Vector2(63, 12.5), Vector2(72, 15.3), Vector2(81.0, 20.5), Vector2(88.5, 24.0), Vector2(99.0, 25.5), Vector2(112.0, 31.0), Vector2(140, 36)]],
	[1.28, [Vector2(-7.0, 9.6), Vector2(-9.0, 4.7), Vector2(-9.5, -2.7), Vector2(-11.5, -6.9)]],
	[1.02, [Vector2(7.9, 9.36), Vector2(8.2, 4.8), Vector2(9.4, 0.2), Vector2(12.4, -5.2)]],
	[1.20, [Vector2(34.5, 8.7), Vector2(36, 3), Vector2(47, 2.0), Vector2(59, 1.1), Vector2(60.4, 6.47)]],
]

# Parked scenery: position, yaw and dirt pad radii. Leave the gates and road centres clear.
const CAMP_CAR := Vector2(12.5, 13.4)
const PARKED_VEHICLES := {
	"vehicle_car_1": [CAMP_CAR, 1.49, Vector2(3.60, 2.40)],
	"vehicle_car_2": [Vector2(-47.5, 15.4), 1.65, Vector2(3.70, 2.40)],
	"vehicle_car_3": [Vector2(-25.8, 14.1), -1.48, Vector2(3.65, 2.50)],
	"vehicle_ambulance_1": [Vector2(29.6, -1.2), 1.49, Vector2(3.85, 2.40)],
	"vehicle_ambulance_2": [Vector2(42.4, -1.2), -1.55, Vector2(3.55, 2.35)],
	"vehicle_police_1": [Vector2(53.5, 4.4), 1.53, Vector2(3.70, 2.20)],
	"vehicle_police_2": [Vector2(64.4, 2.3), 1.51, Vector2(3.60, 2.35)],
	"vehicle_electro_1": [Vector2(81.0, 26.1), 1.48, Vector2(3.90, 2.55)],
	"vehicle_electro_2": [Vector2(106.4, 33.7), -0.08, Vector2(2.55, 4.05)],
}

# The camp's turnaround and the service yard.
const COURTYARDS := [
	[Vector2(0.0, 7.2), Vector2(7.15, 4.65)],
	[Vector2(46.9, 3.3), Vector2(5.2, 3.0)],
	[Vector2(11.5, 10.9), Vector2(4.4, 2.4)],
]

# Measured step or gate approaches. Position is local to the model, the other end is on a street.
const ENTRANCES := {
	"house": [Vector2(0.52, 5.05), Vector2(-42.0, 11.71), 0.77],
	"house_1": [Vector2(-4.20, 2.02), Vector2(-29.5, 10.64), 0.87],
	"house_2": [Vector2(-0.65, 4.92), Vector2(-11.5, -6.9), 0.76],
	"house_3": [Vector2(-1.43, 3.60), Vector2(12.4, -5.2), 0.76],
	"house_4": [Vector2(0.0, 5.10), Vector2(-39.6, 11.51), 0.86],
	"house_5": [Vector2(-2.52, 3.37), Vector2(-16.1, 9.88), 0.82],
	"house_6": [Vector2(3.25, 1.40), Vector2(0.41, 9.49), 0.86],
	"med_station": [Vector2(4.85, -1.02), Vector2(36, 3), 1.22],
	"police_station": [Vector2(6.55, 0.0), Vector2(59, 1.1), 1.32],
	"electro_station": [Vector2(11.25, 0.0), Vector2(88.5, 24.0), 2.05],
}

static func site_point(site: Array, point: Vector2) -> Vector2:
	return site[1] + (point * float(SCALES[site[0]])).rotated(-float(site[2]))

static func local_point(site: Array, point: Vector2) -> Vector2:
	return (point - Vector2(site[1])).rotated(float(site[2])) / float(SCALES[site[0]])

static func roads() -> Array:
	var segments: Array = []
	for street: Array in STREETS:
		var points: Array = street[1]
		for i in range(1, points.size()):
			segments.append([points[i - 1], points[i], street[0]])
	for site: Array in HOUSES + STATIONS:
		var entrance: Array = ENTRANCES[site[0]]
		segments.append([entrance[1], site_point(site, entrance[0]), entrance[2]])
	segments.append([Vector2(19.7, 8.9), site_point(HOUSES[3], Vector2(1.38, 2.0)), 1.16])
	return segments

static func clear_ground(at: Vector2, margin: float, segments: Array) -> bool:
	for segment: Array in segments:
		var clearance: float = segment[2] + margin
		var closest := Geometry2D.get_closest_point_to_segment(at, segment[0], segment[1])
		if at.distance_squared_to(closest) < clearance * clearance:
			return true
	for yard: Array in COURTYARDS:
		var radii: Vector2 = yard[1] + Vector2.ONE * margin
		if ((at - yard[0]) / radii).length_squared() < 1.0:
			return true
	for id: String in PARKED_VEHICLES:
		var parking: Array = PARKED_VEHICLES[id]
		var radii: Vector2 = parking[2] + Vector2.ONE * margin
		if ((at - parking[0]) / radii).length_squared() < 1.0:
			return true
	return false

const LAYOUTS := {
	"house": {
		"sections": [
			[Rect2(-2.59, -0.78, 0.17, 3.72), 3.60],
			[Rect2(2.43, -0.78, 0.17, 3.72), 3.60],
			[Rect2(-2.60, -0.82, 5.20, 0.17), 3.60],
			[Rect2(-2.59, 2.84, 2.41, 0.16), 3.60],
			[Rect2(0.70, 2.84, 1.90, 0.16), 3.60],
			[Rect2(-0.18, 2.84, 0.88, 0.16), 3.60, 2.31],
			[Rect2(-2.01, -3.93, 4.01, 3.07), 2.05],
			[Rect2(-2.23, 3.07, 1.78, 0.62), 1.08],
			[Rect2(1.20, 3.18, 1.12, 0.65), 1.34],
			[Rect2(-2.19, 4.02, 0.16, 0.16), 2.62],
			[Rect2(2.27, 4.02, 0.16, 0.16), 2.62],
			[Rect2(-2.14, 0.42, 0.94, 0.50), 1.18, 0.594],
			[Rect2(1.21, -0.40, 0.99, 0.34), 1.79, 0.594],
		],
		"floors": [
			[Rect2(-2.22, 2.94, 4.73, 1.27), 0.594, 0.50],
			[Rect2(-2.53, -0.69, 5.06, 3.66), 0.594, 0.50],
		],
		"stairs": [[Rect2(-0.24, 4.10, 1.46, 0.67), 0.0, 0.594, Vector2.UP]],
	},
	"house_1": {
		"sections": [
			# Ground-floor room on the west porch, through the open door.
			[Rect2(-2.18, -1.25, 0.16, 2.75), 4.1],
			[Rect2(-2.18, 2.34, 0.16, 1.48), 4.1],
			[Rect2(-2.18, 1.50, 0.16, 0.84), 4.1, 1.88],
			[Rect2(1.56, -1.25, 0.16, 5.08), 4.1],
			[Rect2(-2.13, 3.72, 3.83, 0.14), 4.1],
			[Rect2(-2.13, -1.26, 3.83, 0.14), 4.1],
			[Rect2(-1.60, -4.08, 3.04, 2.88), 2.49],
			[Rect2(-3.08, -1.21, 0.16, 2.94), 0.87, 0.44],
			[Rect2(-3.08, 2.63, 0.16, 1.14), 0.87, 0.44],
			[Rect2(-3.08, 3.70, 1.06, 0.14), 0.93, 0.42],
			[Rect2(2.89, -1.26, 0.15, 4.51), 1.05, 0.42],
			[Rect2(0.68, -0.89, 0.70, 1.40), 0.92, 0.444],
			[Rect2(-1.80, -0.70, 0.94, 0.50), 1.03, 0.444],
			[Rect2(0.52, 3.16, 0.87, 0.34), 1.64, 0.444],
		],
		"floors": [
			[Rect2(-3.15, -1.18, 1.06, 4.99), 0.444, 0.41],
			[Rect2(-2.12, -1.13, 3.72, 4.87), 0.444, 0.37],
			[Rect2(1.62, -1.21, 1.39, 4.43), 0.44, 0.37],
		],
		"stairs": [[Rect2(-3.80, 1.70, 0.71, 0.99), 0.0, 0.444, Vector2.RIGHT]],
	},
	"house_2": {
		"sections": [
			[Rect2(-3.62, -4.20, 0.19, 6.42), 3.42],
			[Rect2(2.38, -4.20, 0.20, 6.42), 3.42],
			[Rect2(-3.62, -3.99, 6.20, 0.24), 3.42],
			[Rect2(-3.62, 2.10, 2.42, 0.15), 3.42],
			[Rect2(-0.22, 2.10, 2.80, 0.15), 3.42],
			[Rect2(-1.20, 2.10, 0.98, 0.15), 3.42, 2.32],
			[Rect2(2.72, 0.50, 1.24, 1.57), 1.00],
			[Rect2(-3.67, 3.28, 0.25, 0.89), 2.85],
			[Rect2(2.45, 3.30, 0.24, 0.85), 2.85],
			[Rect2(-3.12, 2.75, 1.50, 0.54), 1.10, 0.61],
			[Rect2(0.52, 2.74, 1.57, 0.53), 1.10, 0.61],
			[Rect2(-3.21, -3.49, 0.88, 1.42), 1.10, 0.615],
			[Rect2(0.98, -3.47, 1.02, 0.34), 1.82, 0.615],
			[Rect2(-3.45, -0.28, 1.12, 0.54), 2.07, 0.615],
			[Rect2(1.03, 0.39, 1.16, 0.58), 1.21, 0.615],
		],
		"floors": [
			[Rect2(-3.63, 2.12, 6.28, 1.83), 0.615, 0.45],
			[Rect2(-3.50, -3.84, 5.96, 6.02), 0.615, 0.45],
		],
		"stairs": [[Rect2(-1.30, 3.87, 1.64, 0.70), 0.075, 0.615, Vector2.UP]],
	},
	"house_3": {
		"sections": [
			[Rect2(-4.30, -4.42, 0.17, 5.75), 3.2],
			[Rect2(4.00, -4.42, 0.18, 5.75), 3.2],
			[Rect2(-4.29, -4.42, 8.47, 0.16), 3.2],
			[Rect2(-4.29, 1.17, 5.10, 0.16), 3.2],
			[Rect2(1.95, 1.17, 2.22, 0.16), 3.2],
			[Rect2(0.81, 1.17, 1.14, 0.16), 3.2, 2.08],
			[Rect2(-4.15, 2.37, 0.16, 0.18), 2.67],
			[Rect2(-0.57, 2.37, 0.16, 0.18), 2.67],
			[Rect2(2.36, -3.75, 1.37, 0.66), 0.74],
			[Rect2(-3.74, -3.70, 1.42, 0.47), 1.58],
			[Rect2(-3.61, -0.49, 0.91, 0.39), 1.56],
			[Rect2(-0.82, -3.80, 0.75, 0.49), 0.92],
		],
		"floors": [[Rect2(-4.12, 1.30, 3.66, 1.31), 0.555, 0.50]],
		"stairs": [[Rect2(-2.09, 2.57, 1.46, 0.61), 0.0, 0.555, Vector2.UP]],
	},
	"house_4": {
		"sections": [
			[Rect2(-2.56, -3.78, 1.20, 5.34), 4.12],
			[Rect2(1.27, -3.78, 1.30, 5.34), 4.12],
			[Rect2(-1.36, -3.78, 2.63, 0.30), 4.12],
			[Rect2(-1.36, 1.46, 0.12, 0.20), 4.12],
			[Rect2(-0.23, 1.46, 1.50, 0.20), 4.12],
			[Rect2(-1.24, 1.46, 1.01, 0.20), 4.12, 2.93],
			[Rect2(-2.61, 1.55, 0.13, 1.96), 1.91, 1.00],
			[Rect2(2.38, 1.55, 0.13, 1.96), 1.91, 1.00],
			[Rect2(-2.53, 3.38, 1.80, 0.15), 1.93, 1.00],
			[Rect2(0.73, 3.38, 1.79, 0.15), 1.93, 1.00],
			[Rect2(0.44, -3.25, 0.63, 1.28), 1.52, 1.009],
			[Rect2(-1.23, -3.25, 0.79, 0.34), 2.23, 1.009],
			[Rect2(0.43, -0.25, 0.66, 0.48), 1.61, 1.009],
		],
		"floors": [
			[Rect2(-2.52, 1.55, 5.03, 1.99), 1.009, 0.85],
			[Rect2(-1.40, -3.52, 2.74, 5.12), 1.009, 0.85],
		],
		"stairs": [[Rect2(-0.78, 3.50, 1.57, 1.21), 0.075, 1.009, Vector2.UP]],
	},
	"house_5": {
		"sections": [
			[Rect2(-1.18, -4.61, 0.14, 7.58), 3.45],
			[Rect2(-1.18, 3.83, 0.14, 0.58), 3.45],
			[Rect2(-1.18, 2.97, 0.14, 0.86), 3.45, 2.47],
			[Rect2(1.66, -4.61, 0.14, 9.02), 3.45],
			[Rect2(-1.15, -4.61, 2.94, 0.15), 3.45],
			[Rect2(-1.15, 4.27, 2.94, 0.14), 3.45],
			[Rect2(-1.85, 2.75, 0.68, 0.12), 1.46],
			[Rect2(-1.85, 3.90, 0.68, 0.12), 1.46],
			[Rect2(0.77, -4.18, 0.68, 1.36), 1.18, 0.686],
			[Rect2(-0.89, -4.19, 0.80, 0.41), 2.04, 0.686],
			[Rect2(0.72, -0.84, 0.79, 0.49), 2.13, 0.686],
			[Rect2(0.68, 1.06, 0.83, 0.42), 1.89, 0.686],
		],
		"floors": [
			[Rect2(-1.47, 2.85, 0.37, 1.08), 0.686, 0.61],
			[Rect2(-1.13, -4.48, 2.86, 8.82), 0.686, 0.59],
		],
		"stairs": [[Rect2(-2.16, 2.85, 0.74, 1.08), 0.04, 0.686, Vector2.RIGHT]],
	},
	"house_6": {
		"sections": [
			[Rect2(-2.74, -2.44, 0.17, 6.96), 4.45],
			[Rect2(-2.71, -2.49, 3.68, 0.15), 4.45],
			[Rect2(-2.71, 4.42, 3.68, 0.16), 4.45],
			[Rect2(0.78, -2.43, 0.18, 3.35), 4.45],
			[Rect2(0.78, 1.79, 0.18, 2.73), 4.45],
			[Rect2(0.78, 0.92, 0.18, 0.87), 4.45, 1.99],
			[Rect2(-2.08, -4.60, 3.11, 2.19), 2.61],
			[Rect2(2.13, -2.26, 0.15, 2.62), 1.15, 0.57],
			[Rect2(2.13, 2.29, 0.15, 2.16), 1.15, 0.57],
			[Rect2(0.91, 4.29, 1.32, 0.14), 1.18, 0.57],
			[Rect2(-2.31, -1.87, 0.98, 0.54), 1.19, 0.583],
			[Rect2(-2.26, 2.64, 0.73, 1.34), 1.10, 0.583],
			[Rect2(-0.69, 3.86, 1.12, 0.34), 1.80, 0.583],
		],
		"floors": [
			[Rect2(0.83, -2.35, 1.44, 6.84), 0.583, 0.52],
			[Rect2(-2.68, -2.36, 3.61, 6.81), 0.583, 0.53],
		],
		"stairs": [[Rect2(2.20, 0.37, 0.60, 1.93), 0.08, 0.583, Vector2.LEFT]],
	},
}
