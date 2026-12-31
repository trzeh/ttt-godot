# Zasady i limity gry wieloosobowej.
extends RefCounted

const MAX_PLAYERS := 8
const MIN_PLAYERS := 2
const AVATAR_SIZE := 128
const INTRO_TIME := 3.0
const GRACE_TIME := 8.0  # zapas na opóźnienia, zanim runda skończy się bez wyniku
const SUMMARY_TIME := 6.0
const MAX_HEALTH := 100
const NO_RESULT_DAMAGE := 35
const SUDDEN_DEATH_LEVEL := 10
const MAX_NICK_LENGTH := 20
# Osiem awatarów musi zmieścić się w jednej wiadomości WebRTC.
const MAX_AVATAR_LENGTH := 24000
const MAX_PENDING_LINKS := 16
# Nazwa eventu -> limit czasu w sekundach (musi zgadzać się z time_limit w skrypcie eventu).
const EVENTS := {
	"example": 10.0,
	"quiz": 15.0,
	"mash": 8.0,
	"mole": 25.0,
}


static func event_path(event_name: String) -> String:
	return "res://scripts/events/%s_event.gd" % event_name
