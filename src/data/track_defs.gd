class_name TrackDefs
extends RefCounted
## Track layouts. Each track is a closed spline through control points
## [x, z, height]. Features are placed at a fractional control-point index
## ("at": 3.5 = halfway between point 3 and point 4).
##
## Feature types:
##   boost  - boost pad. lat = lateral offset (m) from centre.
##   ramp   - kicker ramp. h = height, w = width, lat = offset.
##   gap    - missing road section (a jump!). len = metres. A kicker is
##            added automatically right before it.

const THEMES := {
	"meadow": {
		"sky_top": Color(0.25, 0.5, 0.9), "sky_horizon": Color(0.7, 0.85, 1.0),
		"ground": Color(0.32, 0.6, 0.25), "ground2": Color(0.25, 0.5, 0.2),
		"runoff": Color(0.82, 0.74, 0.5), "wall": Color(0.95, 0.95, 0.95), "wall2": Color(0.85, 0.1, 0.1),
		"road": Color(0.22, 0.22, 0.25), "fog": Color(0.75, 0.85, 1.0), "fog_density": 0.002,
		"sun": Color(1.0, 0.96, 0.88), "sun_energy": 1.2, "sun_pitch": -50.0, "sun_yaw": 30.0, "ambient": 0.6,
		"props": ["tree", "tree", "stand", "flag", "tent", "light"], "hazard": "",
		"music_pitch": 1.0,
	},
	"desert": {
		"sky_top": Color(0.35, 0.45, 0.85), "sky_horizon": Color(1.0, 0.7, 0.45),
		"ground": Color(0.85, 0.6, 0.35), "ground2": Color(0.75, 0.5, 0.28),
		"runoff": Color(0.9, 0.72, 0.5), "wall": Color(0.95, 0.85, 0.7), "wall2": Color(0.8, 0.35, 0.1),
		"road": Color(0.3, 0.26, 0.24), "fog": Color(1.0, 0.75, 0.55), "fog_density": 0.003,
		"sun": Color(1.0, 0.75, 0.5), "sun_energy": 1.3, "sun_pitch": -22.0, "sun_yaw": 200.0, "ambient": 0.55,
		"props": ["cactus", "rock", "rock", "flag", "billboard"], "hazard": "river",
		"music_pitch": 1.0,
	},
	"forest": {
		"sky_top": Color(0.3, 0.55, 0.85), "sky_horizon": Color(0.8, 0.9, 0.95),
		"ground": Color(0.2, 0.42, 0.2), "ground2": Color(0.16, 0.35, 0.15),
		"runoff": Color(0.45, 0.36, 0.25), "wall": Color(0.55, 0.4, 0.25), "wall2": Color(0.95, 0.85, 0.2),
		"road": Color(0.24, 0.24, 0.26), "fog": Color(0.7, 0.8, 0.85), "fog_density": 0.004,
		"sun": Color(1.0, 0.95, 0.85), "sun_energy": 1.1, "sun_pitch": -40.0, "sun_yaw": 120.0, "ambient": 0.55,
		"props": ["pine", "pine", "pine", "tree", "rock"], "hazard": "",
		"music_pitch": 1.0,
	},
	"night": {
		"sky_top": Color(0.02, 0.02, 0.08), "sky_horizon": Color(0.2, 0.1, 0.3),
		"ground": Color(0.12, 0.12, 0.15), "ground2": Color(0.1, 0.1, 0.12),
		"runoff": Color(0.3, 0.3, 0.36), "wall": Color(0.1, 0.9, 1.0), "wall2": Color(1.0, 0.2, 0.7),
		"road": Color(0.27, 0.27, 0.32), "fog": Color(0.15, 0.08, 0.25), "fog_density": 0.0025,
		"sun": Color(0.7, 0.72, 1.0), "sun_energy": 0.75, "sun_pitch": -55.0, "sun_yaw": 60.0, "ambient": 1.0,
		"props": ["building", "building", "building", "lamp"], "hazard": "", "night": true,
		"music_pitch": 1.0,
	},
	"stadium": {
		"sky_top": Color(0.2, 0.45, 0.9), "sky_horizon": Color(0.75, 0.88, 1.0),
		"ground": Color(0.3, 0.55, 0.28), "ground2": Color(0.36, 0.62, 0.3),
		"runoff": Color(0.3, 0.6, 0.3), "wall": Color(0.95, 0.95, 0.95), "wall2": Color(0.1, 0.3, 0.9),
		"road": Color(0.2, 0.2, 0.23), "fog": Color(0.75, 0.85, 1.0), "fog_density": 0.002,
		"sun": Color(1.0, 0.97, 0.9), "sun_energy": 1.2, "sun_pitch": -55.0, "sun_yaw": -30.0, "ambient": 0.6,
		"props": ["stand", "stand", "billboard", "flag", "light", "tent"], "hazard": "",
		"music_pitch": 1.0,
	},
	"snow": {
		"sky_top": Color(0.45, 0.6, 0.85), "sky_horizon": Color(0.9, 0.93, 1.0),
		"ground": Color(0.92, 0.94, 0.98), "ground2": Color(0.82, 0.86, 0.95),
		"runoff": Color(0.85, 0.9, 1.0), "wall": Color(0.2, 0.5, 0.9), "wall2": Color(0.95, 0.95, 1.0),
		"road": Color(0.32, 0.34, 0.4), "fog": Color(0.88, 0.9, 0.98), "fog_density": 0.005,
		"sun": Color(1.0, 0.98, 0.95), "sun_energy": 1.0, "sun_pitch": -30.0, "sun_yaw": 150.0, "ambient": 0.7,
		"props": ["snowpine", "snowpine", "snowpine", "rock"], "hazard": "",
		"music_pitch": 1.0,
	},
	"volcano": {
		"sky_top": Color(0.12, 0.04, 0.05), "sky_horizon": Color(0.6, 0.2, 0.1),
		"ground": Color(0.12, 0.08, 0.08), "ground2": Color(0.18, 0.1, 0.08),
		"runoff": Color(0.2, 0.15, 0.13), "wall": Color(0.25, 0.2, 0.2), "wall2": Color(1.0, 0.45, 0.0),
		"road": Color(0.18, 0.16, 0.17), "fog": Color(0.45, 0.15, 0.08), "fog_density": 0.006,
		"sun": Color(1.0, 0.55, 0.35), "sun_energy": 0.9, "sun_pitch": -35.0, "sun_yaw": 250.0, "ambient": 0.45,
		"props": ["rock", "rock", "spire"], "hazard": "lava",
		"music_pitch": 1.0,
	},
	"sky": {
		"sky_top": Color(0.15, 0.35, 0.85), "sky_horizon": Color(0.95, 0.85, 0.95),
		"ground": Color(0.95, 0.95, 1.0), "ground2": Color(0.85, 0.88, 1.0),
		"runoff": Color(0.55, 0.6, 0.75), "wall": Color(1.0, 0.85, 0.2), "wall2": Color(0.2, 0.25, 0.35),
		"road": Color(0.2, 0.22, 0.3), "fog": Color(0.9, 0.88, 1.0), "fog_density": 0.002,
		"sun": Color(1.0, 0.95, 0.9), "sun_energy": 1.25, "sun_pitch": -25.0, "sun_yaw": 300.0, "ambient": 0.7,
		"props": [], "hazard": "clouds",
		"music_pitch": 1.0,
	},
}

# Inherit the road and lighting defaults, then set each circuit's palette.
const HORIZON := {
	"coast": {"base": "meadow", "ground": Color("f9db97"), "ground2": Color("d8ae70"),
		"sky_top": Color("0079c4"), "sky_horizon": Color("91eeef"), "fog": Color("80dce4"),
		"wall2": Color("009a9e"), "hazard": "sea", "props": ["palm","palm","palm","beacon","tent"]},
	"grove": {"base": "forest", "ground": Color("719557"), "ground2": Color("468568"),
		"sky_top": Color("7863bc"), "sky_horizon": Color("ffbca8"), "fog": Color("e6a1b0"),
		"wall": Color("53203a"), "wall2": Color("ffa4be"), "sun": Color("ffd5bd"),
		"sun_pitch": -24.0, "props": ["bloom","bloom","bloom","pine","pagoda"]},
	"ion": {"base": "night", "sky_top": Color("080726"), "sky_horizon": Color("892263"),
		"wall": Color("96ff40"), "wall2": Color("8e36ef"), "fog": Color("431877"),
		"props": ["building","building","lamp","spire"]},
	"harvest": {"base": "meadow", "sky_top": Color("534778"), "sky_horizon": Color("ffac59"),
		"fog": Color("ef9c59"), "sun": Color("ffb961"), "sun_pitch": -15.0,
		"wall2": Color("504486"), "ground": Color("dd923f"), "ground2": Color("b46828"),
		"props": ["tree","pine","balloon","tree","rock"]},
}

const BASE_TRACKS := [
	{
		"id": "kenny_raceway", "name": "Kenny Raceway", "theme": "meadow", "width": 16.0, "bank": 0.6,
		"song": "Chiptune",
		"desc": "The original home of Kenny's Racing Game, rebuilt. Fast, friendly, one big crest.",
		"points": [[0, 0, 0], [120, 0, 0], [200, -10, 0], [250, -60, 1], [245, -135, 3], [185, -175, 4],
			[115, -160, 3], [55, -195, 1], [-25, -235, 0], [-115, -225, 2], [-165, -160, 6],
			[-150, -90, 6], [-195, -35, 2], [-175, 35, 0], [-90, 40, 0]],
		"features": [
			{"type": "boost", "at": 0.5, "lat": 0},
			{"type": "ramp", "at": 13.55, "lat": 0, "w": 19, "h": 0.9},
			{"type": "boost", "at": 12.6, "lat": -4},
		],
	},
	{
		"id": "pine_valley", "name": "Pine Valley", "theme": "forest", "width": 15.0, "bank": 0.9,
		"song": "Celtic jig",
		"desc": "Roller-coaster hills through the pines. Crests will send you flying.",
		"points": [[0, 0, 0], [100, -20, 5], [170, -90, 12], [160, -180, 14], [90, -232, 8],
			[0, -210, 7], [-60, -262, 2], [-150, -245, 0], [-205, -165, 5], [-175, -85, 10],
			[-232, -12, 5], [-180, 60, 1], [-90, 50, 0]],
		"features": [
			{"type": "ramp", "at": 5.5, "lat": 0, "w": 12, "h": 1.4},
			{"type": "boost", "at": 7.5, "lat": 3},
			{"type": "boost", "at": 0.4, "lat": -3},
			{"type": "ramp", "at": 12.4, "lat": 0, "w": 12, "h": 1.1},
		],
	},
	{
		"id": "harbor_nights", "name": "Harbor Nights", "theme": "night", "width": 15.0, "bank": 0.3,
		"song": "Synthwave",
		"desc": "Neon city blocks after dark. Square corners, boost pads, and a sneaky jump.",
		"points": [[0, 0, 0], [160, 0, 0], [200, -30, 0], [200, -130, 0], [170, -160, 0], [80, -160, 0],
			[50, -190, 0], [50, -260, 0], [20, -290, 0], [-100, -290, 0], [-130, -260, 0], [-130, -180, 0],
			[-170, -140, 0], [-220, -140, 0], [-250, -110, 0], [-250, -30, 0], [-220, 0, 0]],
		"features": [
			{"type": "boost", "at": 0.6, "lat": 3}, {"type": "boost", "at": 0.6, "lat": -3},
			{"type": "boost", "at": 2.5, "lat": 0},
			{"type": "ramp", "at": 8.5, "lat": 0, "w": 9, "h": 1.2},
			{"type": "boost", "at": 11.0, "lat": 0},
			{"type": "boost", "at": 15.0, "lat": 2},
		],
	},
	{
		"id": "sunset_canyon", "name": "Sunset Canyon", "theme": "desert", "width": 16.0, "bank": 0.8,
		"song": "Western surf",
		"desc": "Sweeping desert bends and a canyon leap. Keep your speed up!",
		"points": [[0, 0, 2], [140, 10, 2], [260, -20, 4], [330, -100, 8], [300, -200, 10], [200, -240, 8],
			[100, -210, 5], [20, -262, 5], [-80, -300, 5], [-190, -262, 6], [-232, -160, 6], [-180, -80, 3],
			[-100, -60, 2], [-60, 10, 2]],
		"features": [
			{"type": "boost", "at": 0.3, "lat": 0},
			{"type": "gap", "at": 7.55, "len": 14},
			{"type": "boost", "at": 11.5, "lat": 0},
			{"type": "ramp", "at": 2.5, "lat": 4, "w": 6, "h": 1.0},
		],
	},
	{
		"id": "crossroads", "name": "Crossroads Speedway", "theme": "stadium", "width": 17.0, "bank": 1.2,
		"song": "Eurobeat",
		"desc": "A banked figure-eight. Fly over the crossing, or meet traffic in the middle.",
		"points": [[-40, 40, 0], [0, 0, 0], [60, -60, 1], [150, -112, 5], [240, -82, 8], [262, 10, 9],
			[202, 82, 10], [112, 74, 10], [50, 50, 10], [0, 0, 10], [-50, -50, 10], [-140, -102, 7],
			[-240, -82, 3], [-262, 10, 1], [-200, 82, 0], [-112, 72, 0]],
		"features": [
			{"type": "boost", "at": 1.6, "lat": 0},
			{"type": "boost", "at": 9.6, "lat": 0},
			{"type": "ramp", "at": 13.6, "lat": 0, "w": 12, "h": 1.2},
		],
	},
	{
		"id": "glacier_pass", "name": "Glacier Pass", "theme": "snow", "width": 15.0, "bank": 1.0, "grip": 0.82,
		"song": "Ambient",
		"desc": "Icy mountain hairpins. Low grip: drift early, drift often.",
		"points": [[0, 0, 4], [120, -30, 6], [200, -100, 10], [185, -190, 12], [100, -222, 10], [40, -170, 8],
			[-20, -190, 6], [-50, -255, 4], [-140, -262, 6], [-195, -190, 8], [-160, -115, 10], [-215, -40, 6],
			[-145, 22, 4], [-60, 30, 4]],
		"features": [
			{"type": "boost", "at": 0.5, "lat": 0},
			{"type": "ramp", "at": 8.5, "lat": 0, "w": 10, "h": 1.3},
			{"type": "boost", "at": 12.5, "lat": 0},
		],
	},
	{
		"id": "volcano_ridge", "name": "Volcano Ridge", "theme": "volcano", "width": 15.0, "bank": 0.8,
		"song": "Metal",
		"desc": "A ridge road above rivers of lava. Two leaps of faith. Don't look down.",
		"points": [[0, 0, 6], [130, 0, 8], [220, -60, 12], [232, -160, 16], [150, -222, 18], [40, -200, 14],
			[-40, -252, 10], [-140, -232, 9], [-205, -150, 10], [-180, -60, 8], [-110, -20, 6], [-60, 20, 6]],
		"features": [
			{"type": "gap", "at": 0.55, "len": 13},
			{"type": "gap", "at": 6.5, "len": 15},
			{"type": "ramp", "at": 9.5, "lat": 0, "w": 10, "h": 1.3},
		],
	},
	{
		"id": "sky_highway", "name": "Sky Highway", "theme": "sky", "width": 18.0, "bank": 1.3,
		"song": "Liquid drum & bass",
		"desc": "An unfinished freeway above the clouds. Flat out, every gap is a jump.",
		"points": [[0, 0, 40], [200, 0, 40], [320, -60, 44], [362, -180, 48], [300, -300, 50], [160, -332, 46],
			[40, -282, 42], [-60, -332, 40], [-200, -322, 38], [-302, -232, 40], [-302, -100, 42], [-222, -20, 40],
			[-120, 10, 40]],
		"features": [
			{"type": "boost", "at": 0.15, "lat": -4},
			{"type": "gap", "at": 0.6, "len": 16},
			{"type": "boost", "at": 4.6, "lat": 0},
			{"type": "gap", "at": 7.55, "len": 16},
			{"type": "boost", "at": 10.2, "lat": 0},
			{"type": "ramp", "at": 11.6, "lat": 0, "w": 12, "h": 1.4},
		],
	},
	{
		"id": "og_circuit", "name": "OG Circuit", "theme": "meadow", "width": 18.0, "bank": 0.0, "no_reverse": true,
		"song": "Original theme",
		"mesh": "res://assets/tracks/track_2.glb", "mesh_scale": [8.0, 2.0, 8.0], "mesh_y": -0.084,
		"desc": "The original dirt circuit from the very first version of Kenny's Racing Game, exactly as it was built.",
		"points": [[-17.4, 12.2, 0], [-108.4, 12.1, 0], [-125.1, 12.0, 0], [-156.7, 11.9, 0], [-170.4, 5.9, 0], [-177.7, -6.7, 0], [-175.7, -22.9, 0], [-165.7, -33.3, 0], [-154.4, -36.0, 0], [-139.4, -35.9, 0], [-122.1, -36.0, 0], [-98.9, -36.0, 0], [-80.4, -36.0, 0], [-57.9, -36.0, 0], [-39.1, -36.2, 0], [-25.3, -43.4, 0], [-18.7, -57.0, 0], [-22.3, -73.1, 0], [-38.2, -83.5, 0], [-63.9, -93.3, 0], [-86.5, -93.3, 0], [-106.7, -93.1, 0], [-126.4, -93.2, 0], [-144.8, -83.9, 0], [-162.8, -85.5, 0], [-172.9, -92.7, 0], [-177.3, -100.9, 0], [-178.6, -114.7, 0], [-178.5, -127.1, 0], [-178.3, -143.9, 0], [-178.2, -158.2, 0], [-177.2, -171.9, 0], [-171.6, -180.7, 0], [-159.7, -187.3, 0], [-134.6, -180.4, 0], [-130.3, -171.1, 0], [-130.3, -148.7, 0], [-130.0, -128.9, 0], [-123.6, -119.0, 0], [-114.5, -106.9, 0], [-98.5, -106.7, 0], [-79.6, -106.9, 0], [-63.7, -106.9, 0], [-51.7, -107.8, 0], [-43.7, -121.2, 0], [-36.0, -131.8, 0], [-34.7, -141.6, 0], [-37.4, -149.1, 0], [-39.2, -162.4, 0], [-50.9, -165.3, 0], [-66.2, -173.7, 0], [-62.4, -182.4, 0], [-53.6, -178.0, 0], [-44.4, -179.0, 0], [-35.0, -179.0, 0], [-25.1, -188.0, 0], [-11.3, -187.9, 0], [4.8, -188.0, 0], [15.8, -185.6, 0], [23.0, -180.3, 0], [28.7, -170.8, 0], [29.8, -156.4, 0], [29.5, -131.0, 0], [29.7, -112.1, 0], [29.8, -87.5, 0], [29.6, -66.2, 0], [29.7, -39.8, 0], [36.8, -23.7, 0], [40.5, -11.3, 0], [56.3, -11.2, 0], [69.8, -12.6, 0], [74.3, -26.4, 0], [77.3, -33.4, 0], [77.6, -51.2, 0], [77.6, -72.8, 0], [77.4, -101.1, 0], [77.7, -127.5, 0], [77.6, -147.3, 0], [78.7, -163.5, 0], [87.0, -174.9, 0], [96.9, -179.3, 0], [117.1, -179.9, 0], [128.2, -177.5, 0], [138.0, -168.6, 0], [141.2, -158.9, 0], [141.7, -143.4, 0], [141.6, -127.5, 0], [141.7, -107.9, 0], [141.6, -84.3, 0], [141.7, -32.1, 0], [141.1, -7.5, 0], [137.7, 0.8, 0], [132.1, 6.9, 0], [124.6, 10.9, 0], [113.7, 12.1, 0], [96.8, 12.0, 0], [64.9, 2.5, 0], [38.6, 2.4, 0], [13.6, 12.1, 0], [-6.8, 12.0, 0]],
		"features": [],
	},
	{
		"id": "palm_bay", "name": "Palm Bay", "theme": "coast", "width": 18.0, "bank": 0.65,
		"song": "Salt Spray  /  Calypso",
		"desc": "Sweep past the lighthouses and line up the beach straight for a double boost.",
		"points": [[0, 0, 0], [115, 0, 0], [198, -42, 2], [225, -125, 4], [176, -188, 3], [104, -185, 1],
			[30, -123, 0], [-53, -130, 0], [-130, -164, 2], [-199, -117, 3], [-186, -38, 1], [-108, 0, 0]],
		"features": [{"type":"boost","at": 11.55,"lat": 0}, {"type":"boost","at": 0.55,"lat": 0},
			{"type":"ramp","at": 5.5,"lat": -3,"w": 8,"h": 0.8}],
	},
	{
		"id": "petal_pass", "name": "Petal Pass", "theme": "grove", "width": 15.0, "bank": 1.0,
		"song": "Silk Road  /  Lo-fi beats",
		"desc": "Climb through cherry groves. Brake before the summit for two downhill switchbacks.",
		"points": [[0, 0, 0], [110, 0, 2], [167, -49, 6], [142, -112, 10], [48, -134, 15], [15, -192, 19],
			[65, -248, 20], [57, -318, 18], [-20, -335, 14], [-81, -287, 11], [-73, -213, 9],
			[-110, -168, 7], [-194, -159, 5], [-227, -89, 3], [-164, -18, 1], [-87, 0, 0]],
		"features": [{"type":"boost","at": 3.6,"lat": 0}, {"type":"boost","at": 11.45,"lat": 2}],
	},
	{
		"id": "golden_fields", "name": "Golden Fields", "theme": "harvest", "width": 17.0, "bank": 0.8,
		"song": "Updraft  /  Disco funk",
		"desc": "Chase the balloons over rolling farmland. Take the launch ramp or hug the inside.",
		"points": [[0, 0, 0], [105, 0, 0], [199, 49, 4], [282, 24, 8], [297, -72, 11], [202, -146, 7],
			[159, -231, 4], [75, -259, 2], [-23, -210, 6], [-115, -235, 10], [-204, -183, 12],
			[-192, -100, 7], [-120, -12, 1]],
		"features": [{"type":"ramp","at": 4.55,"lat": 3,"w": 9,"h": 1.0},
			{"type":"boost","at": 4.2,"lat": 3}, {"type":"boost","at": 9.4,"lat": 0}],
	},
	{
		"id": "ion_loop", "name": "Ion Loop", "theme": "ion", "width": 16.0, "bank": 1.0,
		"song": "Overvolt  /  Trance",
		"desc": "A midnight street sprint. Save nitro for the long boulevard after the neon hairpin.",
		"points": [[0, 0, 0], [165, 0, 0], [230, -52, 0], [228, -147, 2], [175, -190, 3], [116, -152, 2],
			[74, -89, 1], [7, -104, 1], [-12, -199, 4], [-81, -252, 6], [-205, -249, 5],
			[-254, -181, 2], [-252, -54, 0], [-196, 0, 0]],
		"features": [{"type":"boost","at": 0.65,"lat": -3}, {"type":"boost","at": 7.5,"lat": 0},
			{"type":"boost","at": 11.45,"lat": 3}],
	},
]

const CUPS := [
	{"id": "rookie", "name": "Rookie Cup", "color": Color(0.3, 0.8, 0.3), "tracks": ["kenny_raceway", "pine_valley", "harbor_nights", "sunset_canyon"]},
	{"id": "turbo", "name": "Turbo Cup", "color": Color(1.0, 0.6, 0.1), "tracks": ["crossroads", "glacier_pass", "volcano_ridge", "sky_highway"]},
	{"id": "champion", "name": "Champion Cup", "color": Color(0.9, 0.2, 0.3), "tracks": ["sky_highway_r", "kenny_raceway_r", "volcano_ridge_r", "harbor_nights_r"]},
	{"id": "legend", "name": "Legend Cup", "color": Color(0.7, 0.3, 1.0), "tracks": ["pine_valley_r", "sunset_canyon_r", "glacier_pass_r", "crossroads_r"]},
	{"id": "horizon", "name": "Horizon Cup", "color": Color("42f4d2"), "tracks": ["palm_bay","petal_pass","golden_fields","ion_loop"]},
]

static var _cache: Array = []

## All tracks, including generated reverse variants.
static func all() -> Array:
	if _cache.is_empty():
		for t in BASE_TRACKS:
			_cache.append(t)
		for t in BASE_TRACKS:
			if not t.get("no_reverse", false):
				_cache.append(_reversed(t))
	return _cache

static func get_track(id: String) -> Dictionary:
	for t in all():
		if t.id == id:
			return t
	return all()[0]

static func theme_of(track: Dictionary) -> Dictionary:
	if HORIZON.has(track.theme):
		var overrides: Dictionary = HORIZON[track.theme]
		var result: Dictionary = THEMES[overrides.base].duplicate()
		result.merge(overrides, true)
		return result
	return THEMES[track.theme]

static func _reversed(t: Dictionary) -> Dictionary:
	var r := t.duplicate(true)
	r.id = t.id + "_r"
	r.name = t.name + " R"
	r.reverse = true
	r.desc = "Reverse layout. " + t.desc
	var pts: Array = t.points.duplicate(true)
	var n := pts.size()
	# Keep point 0 as the start line; reverse the order of the rest.
	var rp := [pts[0]]
	for i in range(n - 1, 0, -1):
		rp.append(pts[i])
	r.points = rp
	var feats := []
	for f in t.features:
		var nf: Dictionary = f.duplicate()
		nf.at = fposmod(float(n) - float(f.at), float(n))
		if nf.has("lat"):
			nf.lat = -float(f.lat)
		feats.append(nf)
	r.features = feats
	return r
