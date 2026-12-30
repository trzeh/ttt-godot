# Stałe protokołu - muszą zgadzać się z src/game.ts w repozytorium ttt-backend.
extends RefCounted

const MAX_PLAYERS := 8
const MIN_PLAYERS := 2
const AVATAR_SIZE := 128
const INTRO_TIME := 3.0
# Nazwa eventu -> limit czasu w sekundach (musi zgadzać się z time_limit w skrypcie eventu).
const EVENTS := {
	"example": 10.0,
	"quiz": 15.0,
	"mash": 8.0,
	"mole": 25.0,
}


static func event_path(event_name: String) -> String:
	return "res://scripts/events/%s_event.gd" % event_name
