class_name CarDB
extends RefCounted
## Every drivable car. Stats are on a 1..10 scale and converted to physics
## values in Car.apply_stats().

const KIT := "res://assets/kenney_car_kit/"

const CARS := [
	{"id": "sedan", "class": "C", "price": 0, "name": "Rookie", "model": KIT + "sedan.glb", "speed": 5, "accel": 5, "handling": 6, "drift": 5, "weight": 5, "color": Color(0.95, 0.75, 0.15), "blurb": "Friendly all-rounder. Kenny's first car."},
	{"id": "comet", "class": "B", "price": 0, "name": "Comet RS", "body": "coupe", "speed": 5, "accel": 7, "handling": 7, "drift": 9, "weight": 4, "color": Color("f35a31"), "blurb": "Short wheelbase, quick turn-in and easy slides."},
	{"id": "aero", "class": "S", "price": 11000, "name": "Aero 01", "body": "prototype", "speed": 10, "accel": 6, "handling": 9, "drift": 4, "weight": 3, "color": Color("14bdbc"), "blurb": "A long-tail prototype built for fast, clean lines."},
	{"id": "hatch", "class": "B", "price": 2500, "name": "Hot Hatch", "model": KIT + "hatchbackSports.glb", "speed": 4, "accel": 9, "handling": 8, "drift": 7, "weight": 3, "color": Color(0.2, 0.7, 1.0), "blurb": "Explosive launch and darty steering."},
	{"id": "sport", "class": "B", "price": 2500, "name": "Street Hawk", "model": KIT + "sedanSports.glb", "speed": 7, "accel": 6, "handling": 6, "drift": 8, "weight": 4, "color": Color(0.9, 0.15, 0.2), "blurb": "Born to slide sideways."},
	{"id": "taxi", "class": "C", "price": 0, "name": "Cabbie", "model": KIT + "taxi.glb", "speed": 6, "accel": 6, "handling": 5, "drift": 6, "weight": 5, "color": Color(1.0, 0.8, 0.1), "blurb": "Knows every shortcut. Meter's running."},
	{"id": "police", "class": "B", "price": 2500, "name": "Interceptor", "model": KIT + "police.glb", "speed": 8, "accel": 6, "handling": 5, "drift": 5, "weight": 6, "color": Color(0.15, 0.2, 0.4), "blurb": "High top speed. Nobody gets away."},
	{"id": "formula", "class": "A", "price": 6000, "name": "Formula K", "model": KIT + "race.glb", "speed": 7, "accel": 8, "handling": 10, "drift": 6, "weight": 2, "color": Color(0.1, 0.55, 0.25), "blurb": "Glued to the road. Light as a feather."},
	{"id": "suv", "class": "C", "price": 0, "name": "Trailblazer", "model": KIT + "suv.glb", "speed": 5, "accel": 5, "handling": 4, "drift": 4, "weight": 8, "color": Color(0.35, 0.5, 0.3), "blurb": "Shrugs off off-road and bumps."},
	{"id": "lux", "class": "B", "price": 2500, "name": "Executive", "model": KIT + "suvLuxury.glb", "speed": 7, "accel": 4, "handling": 5, "drift": 4, "weight": 8, "color": Color(0.1, 0.1, 0.12), "blurb": "Smooth, heavy, surprisingly quick."},
	{"id": "van", "class": "C", "price": 0, "name": "Van Go", "model": KIT + "van.glb", "speed": 4, "accel": 7, "handling": 5, "drift": 7, "weight": 7, "color": Color(0.9, 0.9, 0.95), "blurb": "Paint the corners with tire smoke."},
	{"id": "delivery", "class": "C", "price": 0, "name": "Parcel Rocket", "model": KIT + "delivery.glb", "speed": 5, "accel": 5, "handling": 4, "drift": 9, "weight": 7, "color": Color(0.55, 0.35, 0.2), "blurb": "Next-day delivery, drift-day style."},
	{"id": "truck", "class": "C", "price": 0, "name": "Big Rig Jr.", "model": KIT + "truck.glb", "speed": 6, "accel": 3, "handling": 3, "drift": 4, "weight": 10, "color": Color(0.85, 0.4, 0.1), "blurb": "Slow to start. Unstoppable once rolling."},
	{"id": "ambulance", "class": "B", "price": 2500, "name": "Code Red", "model": KIT + "ambulance.glb", "speed": 8, "accel": 5, "handling": 3, "drift": 5, "weight": 8, "color": Color(0.95, 0.95, 0.95), "blurb": "Lights on. Everyone moves over."},
	{"id": "firetruck", "class": "B", "price": 2500, "name": "Blaze", "model": KIT + "firetruck.glb", "speed": 7, "accel": 4, "handling": 3, "drift": 5, "weight": 10, "color": Color(0.85, 0.1, 0.1), "blurb": "The heaviest bumper in town."},
	{"id": "future", "class": "A", "price": 6000, "name": "Neo Racer", "model": KIT + "raceFuture.glb", "speed": 9, "accel": 8, "handling": 8, "drift": 8, "weight": 3, "color": Color(0.6, 0.2, 0.9), "blurb": "Prototype from the year 3000.", "unlock": "rookie"},
	{"id": "toro", "class": "S", "price": 12000, "name": "Toro V12", "model": "res://assets/kenney_racing_kit/raceCarOrange.glb", "speed": 10, "accel": 8, "handling": 7, "drift": 7, "weight": 5, "color": Color(1, 0.55, 0.0), "blurb": "Raging bull. Twelve cylinders of bad temper.", "unlock": "turbo", "yaw": 180.0, "length": 3.1, "paint_mat": "pylon"},
	{"id": "kaiju", "class": "S", "price": 12000, "name": "Kaiju GT", "model": "res://assets/kenney_racing_kit/raceCarWhite.glb", "speed": 9, "accel": 10, "handling": 8, "drift": 7, "weight": 6, "color": Color(0.75, 0.78, 0.82), "blurb": "Monster grip. Monster launch.", "unlock": "champion", "yaw": 180.0, "length": 3.0, "paint_mat": "pylon"},
	{"id":"flatbed", "class":"C", "price": 0, "name":"Sidewinder", "model": KIT+"deliveryFlat.glb", "speed": 6, "accel": 4, "handling": 4, "drift": 9, "weight": 7, "color": Color("11cbb2"), "blurb":"Light rear deck. Loves a long slide."},
	{"id":"tractor", "class":"C", "price": 0, "name":"Haymaker", "model": KIT+"tractor.glb", "speed": 3, "accel": 9, "handling": 7, "drift": 3, "weight": 8, "color": Color("ed513b"), "blurb":"Short gearing and a huge launch."},
	{"id":"hauler", "class":"B", "price": 2200, "name":"Long Haul", "model": KIT+"truckFlat.glb", "speed": 9, "accel": 5, "handling": 4, "drift": 7, "weight": 10, "color": Color("795bf1"), "blurb":"A freight train on the straights. Brake early."},
	{"id":"patrol", "class":"A", "price": 5500, "unlock":"horizon", "name":"Crop Cop", "model": KIT+"tractorPolice.glb", "speed": 7, "accel": 10, "handling": 6, "drift": 8, "weight": 8, "color": Color("3883fa"), "blurb":"A turbo patrol tractor with punch out of bends."},
]

## Colors the AI field is painted with, so the grid looks lively.
const PAINTS := [
	Color(0.9, 0.15, 0.2), Color(0.15, 0.45, 0.95), Color(0.1, 0.7, 0.3), Color(1.0, 0.75, 0.1),
	Color(0.6, 0.2, 0.9), Color(1.0, 0.45, 0.1), Color(0.1, 0.75, 0.8), Color(0.95, 0.95, 0.95),
	Color(0.15, 0.15, 0.18), Color(0.95, 0.4, 0.7),
]

const DRIVER_NAMES := ["Kenny", "Bryan", "Ani", "Max", "Rosa", "Jet", "Nova", "Blitz", "Turbo Tia", "Dash", "Viper", "Ziggy", "Pixel", "Rocco", "Luna", "Sparky"]

## Car classes: performance tier multipliers.
const CLASSES := {
	"C": {"mult": 0.94, "color": Color(0.55, 0.8, 0.55), "name": "C · Street"},
	"B": {"mult": 1.0, "color": Color(0.35, 0.7, 1.0), "name": "B · Sport"},
	"A": {"mult": 1.055, "color": Color(1.0, 0.6, 0.15), "name": "A · Pro"},
	"S": {"mult": 1.11, "color": Color(1.0, 0.3, 0.45), "name": "S · Super"},
}

## Garage upgrades, 3 levels each.
const UPGRADES := [
	{"id": "engine", "name": "Engine", "desc": "+2.5% top speed per level"},
	{"id": "turbo", "name": "Turbo", "desc": "+6% acceleration per level"},
	{"id": "tires", "name": "Tires", "desc": "+grip and steering per level"},
	{"id": "nitro", "name": "Nitro", "desc": "Fills 25% faster per level"},
	{"id": "brakes", "name": "Brakes", "desc": "+6% braking force per level"},
	{"id": "drift", "name": "Drift", "desc": "+8% drift charge per level"},
]
const UPGRADE_COST := [600, 1400, 2800]

## AI driver profiles. rating 0..1 = raw skill.
const DRIVERS := [
	{"name": "Viper", "style": "aggressive", "rating": 0.95, "paint": Color(0.1, 0.75, 0.3)},
	{"name": "Turbo Tia", "style": "nitro", "rating": 0.9, "paint": Color(0.95, 0.4, 0.7)},
	{"name": "Rosa", "style": "consistent", "rating": 0.88, "paint": Color(0.9, 0.15, 0.2)},
	{"name": "Max", "style": "defender", "rating": 0.85, "paint": Color(0.15, 0.45, 0.95)},
	{"name": "Nova", "style": "drifter", "rating": 0.8, "paint": Color(0.6, 0.2, 0.9)},
	{"name": "Ani", "style": "defender", "rating": 0.75, "paint": Color(0.1, 0.75, 0.8)},
	{"name": "Dash", "style": "aggressive", "rating": 0.72, "paint": Color(1.0, 0.45, 0.1)},
	{"name": "Luna", "style": "consistent", "rating": 0.68, "paint": Color(0.95, 0.95, 0.95)},
	{"name": "Rocco", "style": "defender", "rating": 0.62, "paint": Color(0.15, 0.15, 0.18)},
	{"name": "Bryan", "style": "aggressive", "rating": 0.6, "paint": Color(0.9, 0.15, 0.2)},
	{"name": "Jet", "style": "nitro", "rating": 0.56, "paint": Color(0.15, 0.45, 0.95)},
	{"name": "Pixel", "style": "drifter", "rating": 0.52, "paint": Color(1.0, 0.75, 0.1)},
	{"name": "Kenny", "style": "consistent", "rating": 0.48, "paint": Color(0.95, 0.75, 0.15)},
	{"name": "Blitz", "style": "nitro", "rating": 0.42, "paint": Color(1.0, 0.45, 0.1)},
	{"name": "Ziggy", "style": "rookie", "rating": 0.35, "paint": Color(0.1, 0.7, 0.3)},
	{"name": "Sparky", "style": "rookie", "rating": 0.28, "paint": Color(0.95, 0.4, 0.7)},
]
const STYLES := {
	"aggressive": "Brakes late and dives up the inside.",
	"defender": "Covers the inside line when you're close behind.",
	"consistent": "Metronome. Perfect line, no mistakes.",
	"drifter": "Slides every corner and lives on mini-turbos.",
	"nitro": "Saves nitro and fires it on every straight.",
	"rookie": "Quick in bursts, but runs wide under pressure.",
}

static func class_baseline_top(c: String) -> float:
	return (31.0 + 5.0 * 1.0) * CLASSES[c].mult

## Physical performance for a car definition + garage upgrades. Each stat
## clearly changes how the car drives: top speed, launch, power band,
## turn-in, grip, braking.
static func physics(d: Dictionary, upg: Dictionary = {}) -> Dictionary:
	var cm: float = CLASSES[d.get("class", "B")].mult
	var w: float = d.weight
	var h: float = d.handling
	var tires: int = upg.get("tires", 0)
	var out := {}
	out.top = (31.0 + d.speed * 1.0) * cm * (1.0 + 0.025 * upg.get("engine", 0))
	out.accel = (8.5 + d.accel * 1.05 - w * 0.12) * cm * (1.0 + 0.06 * upg.get("turbo", 0))
	out.turn = (1.5 + h * 0.075 - w * 0.012) * (1.0 + 0.025 * tires)
	out.grip = (6.0 + h * 0.6) * (1.0 + 0.05 * tires)
	out.lat_g = (9.5 + h * 0.25 - w * 0.06) * (1.0 + 0.04 * tires) * lerpf(0.97, 1.06, (cm - 0.94) / 0.17)
	out.brake = 22.0 + h * 0.8 - w * 0.4
	out.band = clampf(2.0 + (d.speed - d.accel) * 0.3, 1.2, 3.4)
	return out

## Seconds from 0 to 100 km/h, estimated from the drive model.
static func zero_to_100(d: Dictionary, upg: Dictionary = {}) -> float:
	var p := physics(d, upg)
	var v := 0.0
	var t := 0.0
	while v < 27.78 and t < 30.0:
		var frac := clampf(v / p.top, 0.0, 1.0)
		v += p.accel * (1.0 - pow(frac, p.band) * 0.85) * 0.02
		t += 0.02
	return t

static func get_car(id: String) -> Dictionary:
	for c in CARS:
		if c.id == id:
			return c
	return CARS[0]

static func index_of(id: String) -> int:
	for i in CARS.size():
		if CARS[i].id == id:
			return i
	return 0
