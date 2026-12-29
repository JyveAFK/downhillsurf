extends Node
## Riding with friends at the same moment, through a NoisyServer. Registered as the Friends
## autoload, so a ride lives on from the title screen to the road and back.
##
## One player opens a ride and the others join with that player's share code. The one whose ride
## it is (the host) picks each ride; the others follow by themselves, to the same seed, mountain,
## bends, path, weather and time of day. Everyone waits at the top until all have loaded, then
## the host sets the group off. Whoever comes later starts just behind the host. Riders only see
## each other: nobody touches.
##
## What each game tells the others:
## - about_me() (text, only sent on when it changes): the ride, how far this player has got with
##   it (Phase), and where their road ends, to be sure that it is the same road.
## - a note of the rider, several times a second (FriendRider.pack()), with how far the others'
##   clocks seem to be from this one, so that both sides can work out the difference.
##
## Everything from the others comes from somebody else's computer, so it is checked.

## Who is there, or how the ride is doing, has changed.
signal changed

## How far a player has got with the ride.
enum Phase { TITLE, LOADING, WAITING, RIDING }

const PATH := "user://friends.cfg"
const GAME := "downhillsurf"
## Raise it when a note, about_me() or the way the board rides (rider.gd) changes: friends with
## another version can't be shown in the right place.
const VERSION := 1
## Seconds between messages: any time between these, so that everybody's messages don't stay in
## step with each other. (The clocks are compared by the quickest ones.)
const EVERY := Vector2(0.2, 0.28)
## Seconds between messages on the title screen.
const EVERY_RESTING := 1.0
## Seconds from the host's push to the start: time for everyone to hear of it.
const COUNTDOWN := 3.0
## Clocks are compared by the quickest messages of the last so many seconds.
const CLOCK_WINDOW := 30.0
## What a note's way here takes at its quickest, until both sides can compare (s).
const USUAL_WAY := 0.04
## Bytes before the clocks in a message.
const HEAD := 7
## Ends of roads this close together are the same road (m).
const SAME_ROAD := 0.5
## Each rider's colour, by their number in the ride.
const COLOURS: Array[Color] = [
	Color(0.25, 0.62, 0.68), Color(0.95, 0.45, 0.42), Color(0.45, 0.72, 0.32), Color(0.62, 0.45, 0.9),
	Color(0.98, 0.7, 0.2), Color(0.35, 0.55, 0.98), Color(0.95, 0.5, 0.78), Color(0.85, 0.87, 0.92),
]

var server: NoisyServer
var room: LiveRoom
## The address as the player typed it, or "" for the game's own (server_settings.tres).
var typed_address := ""

## This player's own ride: how far they have got with it, which one it is (it goes up with every
## one the host picks), and where its road ends.
var phase := Phase.TITLE
var ride_number := 0
var road_end := Vector3.ZERO
## When the group sets off (s, this computer's clock), or INF.
var go_at := INF
## Gives the player's own note (Main sets it while there is a rider).
var note := Callable()
## What each friend says about themselves, checked, by number: see read_about().
var about := {}
## The newest note of each friend: [when it was taken (s, their clock), the note].
var notes := {}

var _came := {} # number -> Array of [when, this clock less theirs] for the last notes
var _their_start := {} # number -> which start of their game it is
var _start_id := randi() & 0xFFFF
var _their_gap := {} # number -> the same as the friend sees it: their clock less this one
var _own_choices := {} # what the player had picked before following a friend


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	server = NoisyServer.new()
	server.strGame = GAME
	add_child(server)
	room = LiveRoom.new()
	room.nodServer = server
	room.cbSay = _say
	add_child(room)
	room.heard.connect(_on_heard)
	room.changed.connect(_on_changed)
	server.registered.connect(func(_code: String) -> void: _save())
	_load()


func now() -> float:
	return float(Time.get_ticks_msec()) * 0.001


# --- Being in a ride --------------------------------------------------------------------------

func is_on() -> bool:
	return room.enmState != LiveRoom.State.OUT


## The ride is this player's own.
func is_host() -> bool:
	return is_on() and room.strCode == server.strCode


## Opens a ride of the player's own. Gives back "" or what went wrong.
func open() -> String:
	return await _go_in("")


## Joins the ride of whoever has this share code.
func join(code: String) -> String:
	return await _go_in(code)


func _go_in(code: String) -> String:
	leave()
	var url := NoisyServer.clean_url(address())
	if url.is_empty():
		return "Type the address of a server first."
	if server.strKey.is_empty():
		server.strKey = NoisyServer.new_key()
		server.strCode = NoisyServer.new_code()
	server.strUrl = url
	_save()
	var answer := await server.check()
	if answer.ok:
		answer = await server.register()
	if not answer.ok:
		return str(answer.error)
	ride_number = 0
	room.enter(server.strCode if code.is_empty() else code)
	return ""


func leave() -> void:
	room.leave()


func address() -> String:
	return typed_address if not typed_address.is_empty() else (load("res://server_settings.tres") as ServerSettings).address


func set_player(player_name: String, new_address: String) -> void:
	server.strName = NoisyServer.clean_name(player_name)
	typed_address = "" if NoisyServer.clean_url(new_address) == NoisyServer.clean_url((load("res://server_settings.tres") as ServerSettings).address) else new_address.strip_edges()
	_save()


func _save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("player", "key", server.strKey)
	cf.set_value("player", "code", server.strCode)
	cf.set_value("player", "name", server.strName)
	cf.set_value("server", "address", typed_address)
	cf.save(PATH)


func _load() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	server.strKey = str(cf.get_value("player", "key", ""))
	server.strCode = str(cf.get_value("player", "code", ""))
	server.strName = NoisyServer.clean_name(str(cf.get_value("player", "name", "")))
	typed_address = str(cf.get_value("server", "address", ""))


# --- The others -------------------------------------------------------------------------------

func friend_name(number: int) -> String:
	var n := str(room.dicOthers[number].name) if room.dicOthers.has(number) else ""
	return n if not n.is_empty() else "Rider %d" % number


func colour(number: int) -> Color:
	return COLOURS[posmod(number - 1, COLOURS.size())]


## The number of the friend whose ride it is, or 0: it is the player's own, or they aren't there.
func host_number() -> int:
	for number: int in room.dicOthers:
		if room.dicOthers[number].host:
			return number
	return 0


## The host picks the rides, so the player can't.
func follows() -> bool:
	return is_on() and host_number() != 0


## What the host says about themselves, or empty.
func host_about() -> Dictionary:
	return about.get(host_number(), {})


## The host is on a ride that this player hasn't gone to yet.
func should_follow() -> bool:
	var host := host_about()
	return not host.is_empty() and int(host.phase) != Phase.TITLE and int(host.ride) != ride_number


## Takes the host's ride: the next one Main builds is the same as theirs.
func follow() -> void:
	var host := host_about()
	if _own_choices.is_empty():
		for k: String in CHOICES:
			_own_choices[k] = GameSettings.get(k)
	for k: String in CHOICES:
		GameSettings.set(k, host[k])
	GameSettings.demo = false
	ride_number = host.ride
	begin()


## A new ride starts loading (the host's own, or one just followed).
func begin() -> void:
	if is_host():
		ride_number += 1
	phase = Phase.LOADING
	go_at = INF


## The player's own choices again, after riding a friend's.
func restore_choices() -> void:
	for k: String in _own_choices:
		GameSettings.set(k, _own_choices[k])
	_own_choices.clear()


## This friend is on the same ride, on the same road.
func is_here(number: int) -> bool:
	var a: Dictionary = about.get(number, {})
	return not a.is_empty() and phase != Phase.TITLE and int(a.ride) == ride_number and int(a.phase) >= Phase.WAITING \
			and (a.end as Vector3).distance_to(road_end) < SAME_ROAD


## The friends who are coming on this ride, and whether each is ready: number -> bool.
func group() -> Dictionary:
	var out := {}
	for number: int in about:
		if not (about[number] as Dictionary).is_empty():
			out[number] = is_here(number)
	return out


func all_ready() -> bool:
	return not false in group().values()


## The host sets the group off.
func go() -> void:
	if is_host() and is_inf(go_at):
		go_at = now() + COUNTDOWN


## When the group sets off by this computer's clock: INF while the host hasn't said.
func start_time() -> float:
	if not follows():
		return go_at
	var host := host_about()
	if host.is_empty() or int(host.ride) != ride_number or float(host.go) <= 0.0:
		return INF
	var gap := clock_gap(host_number())
	return float(host.go) + gap if not is_nan(gap) else now()


## How far this computer's clock is ahead of a friend's (s), or NAN before anything came.
## Every note took some time to get here, so it looks more than it is. The friend sees the same
## the other way round, so between the two that time cancels out.
func clock_gap(number: int) -> float:
	var mine := _least(number)
	if is_nan(mine):
		return NAN
	if _their_gap.has(number):
		var both := mine + float(_their_gap[number]) # there and back at the quickest
		if both > 0.0 and both < 2.0:
			return mine - both * 0.5
	return mine - USUAL_WAY


func _least(number: int) -> float:
	var out := INF
	for v: Array in _came.get(number, []): # (Not in a Vector2, which is too coarse for clocks.)
		out = minf(out, v[1])
	return out if is_finite(out) else NAN


# --- What goes over the network ---------------------------------------------------------------

## What the players of a ride have in common, with how many choices there are.
const CHOICES := {"ride_seed": 100000000, "mountain": 4, "bends": 3, "weather": 3, "path_width": 3, "time_of_day": 5}


func about_me() -> String:
	var me := {"v": VERSION, "ride": ride_number, "phase": phase, "end": [road_end.x, road_end.y, road_end.z], "go": go_at if is_finite(go_at) else 0.0}
	for k: String in CHOICES:
		me[k] = GameSettings.get(k)
	return JSON.stringify(me)


## What a friend says about themselves, or empty if it makes no sense or is another version.
static func read_about(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	var said: Dictionary = json.data
	var out := {}
	var most := {"v": VERSION + 1, "ride": 1 << 30, "phase": Phase.size()}
	most.merge(CHOICES)
	for k: String in most:
		var v: Variant = said.get(k)
		if not v is float or not is_finite(v) or v < 0.0 or v >= float(most[k]):
			return {}
		out[k] = int(v)
	if out.v != VERSION:
		return {}
	var end: Variant = said.get("end")
	if not end is Array or end.size() != 3 or not end.all(func(x: Variant) -> bool: return x is float and is_finite(x)):
		return {}
	out.end = Vector3(end[0], end[1], end[2])
	var starts: Variant = said.get("go")
	out.go = float(starts) if starts is float and is_finite(starts) else 0.0
	return out


## What LiveRoom sends: when the note was taken, how many clocks follow, which start of the game
## this is, how far each friend's clock seems off, the note.
func _say() -> PackedByteArray:
	room.fltEvery = randf_range(EVERY.x, EVERY.y) if phase != Phase.TITLE else EVERY_RESTING
	room.strInfo = about_me()
	var out := PackedByteArray()
	out.resize(HEAD)
	out.encode_u32(0, Time.get_ticks_msec() & 0xFFFFFFFF)
	out.encode_u16(5, _start_id)
	var gaps := 0
	for number: int in _came:
		var least := _least(number)
		if not is_nan(least) and number < 256 and gaps < 8:
			var one := PackedByteArray()
			one.resize(9)
			one.encode_u8(0, number)
			one.encode_double(1, least)
			out.append_array(one)
			gaps += 1
	out.encode_u8(4, gaps)
	if note.is_valid() and phase >= Phase.WAITING:
		out.append_array(note.call())
	return out


func _on_heard(number: int, data: Array[PackedByteArray]) -> void:
	for bytes in data:
		if bytes.size() < HEAD or bytes.size() < HEAD + int(bytes[4]) * 9:
			continue
		var taken := float(bytes.decode_u32(0)) * 0.001
		var gap := now() - taken
		if not _came.has(number):
			_came[number] = []
		var came: Array = _came[number]
		if _their_start.get(number) != bytes.decode_u16(5): # they started the game again, with a new clock
			_their_start[number] = bytes.decode_u16(5)
			came.clear()
			_their_gap.erase(number)
			notes.erase(number)
		came.append([now(), gap])
		while now() - came[0][0] > CLOCK_WINDOW:
			came.pop_front()
		for i in int(bytes[4]):
			var at := HEAD + i * 9
			if bytes[at] == room.intNumber and is_finite(bytes.decode_double(at + 1)):
				_their_gap[number] = bytes.decode_double(at + 1)
		var rest := bytes.slice(HEAD + int(bytes[4]) * 9)
		if rest.size() == FriendRider.NOTE_SIZE and (not notes.has(number) or taken > notes[number][0]):
			notes[number] = [taken, rest]


func _on_changed() -> void:
	about.clear()
	for number: int in room.dicOthers:
		about[number] = read_about(str(room.dicOthers[number].info))
	for kept: Dictionary in [notes, _came, _their_gap, _their_start]:
		for number: int in kept.keys():
			if not room.dicOthers.has(number):
				kept.erase(number)
	if not is_on():
		go_at = INF
		if phase == Phase.TITLE:
			restore_choices()
	changed.emit()
