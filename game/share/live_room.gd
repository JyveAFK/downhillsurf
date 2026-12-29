class_name LiveRoom
extends Node
## Being in a game together now, through a NoisyServer (JyveAFK/NoisyServer): a few times a second it sends what is new of the
## player's and gets what is new of the others. The room is that of a player, and has their share code; they open it by going
## in themselves. It keeps one connection open, waits for a friend who isn't there yet, and comes back by itself after
## trouble with the network.
##
## Drop it in: a Node, with nodServer set to a NoisyServer that has an address, key and code. Set cbSay to what gives the bytes
## to send, and strInfo to a little text about the player (it only goes to the others when it changes). Then enter() with
## a share code, or the player's own to open their room. Listen to `heard` for what the others say, and to `said`: only then
## does the server have what cbSay last gave, so until then give it again. It works while the game is paused. Everything from
## the others comes from somebody else's computer: check it.
## The master copy is godot/live_room.gd in JyveAFK/NoisyServer: fix it there.

## What cbSay gave has arrived.
signal said
## What this one sent since the last time, oldest first.
signal heard(intNumber: int, arrData: Array[PackedByteArray])
## Who is in the room, what they say about themselves, or how the room is doing.
signal changed

enum State {
	OUT,     ## In no room. strTrouble says why, if it was not the player who left.
	WAITING, ## Not in yet, or out for the moment: strTrouble says why. It keeps trying.
	IN,
}

enum Step { RESTING, REGISTERING, CONNECTING, ASKING, READING }

## After trouble it tries again so much later (s), and later still when the server says it is too often.
const FLT_AGAIN: float = 3.0
const FLT_TOO_OFTEN: float = 15.0
const FLT_TIMEOUT: float = 8.0
const INT_MOST_BODY: int = 512 * 1024
## The server takes no larger ones.
const INT_MOST_SAID: int = 4096
const INT_MOST_INFO: int = 2000

@export var nodServer: NoisyServer
## Seconds from one message to the next.
@export_range(0.1, 10.0, 0.01) var fltEvery: float = 0.33

var cbSay: Callable = Callable()
var strInfo: String = ""
var enmState: State = State.OUT
var strTrouble: String = ""
## The share code of whose room it is, or "".
var strCode: String = ""
var strHostName: String = ""
## The player's own number in the room, from 1; the host's is not always 1.
var intNumber: int = 0
## The others, by number: {"name": String, "host": bool, "info": String}.
var dicOthers: Dictionary[int, Dictionary] = {}

var _enmStep: Step = Step.RESTING
var _objHttp: HTTPClient = HTTPClient.new()
var _strOpenTo: String = ""     # the address it is connected to
var _fltWait: float = 0.0
var _fltTook: float = 0.0       # since this message was begun
var _bolFresh: bool = false     # a new connection, not one kept from before
var _strRoom: String = ""       # the server's name for the room, and how far this one has heard
var _intLast: int = 0
var _bytBody: PackedByteArray = PackedByteArray()
var _strMessage: String = ""
var _intVisit: int = 0          # goes up with every enter() and leave(), for answers that come too late


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Goes into the room of whoever has this share code. With the player's own code it opens it.
func enter(strCodeOf: String) -> void:
	if strCodeOf == strCode and enmState != State.OUT:
		return
	leave()
	strCode = strCodeOf
	_change(State.WAITING, "")


## Out of the room, and tells the server.
func leave() -> void:
	if strCode.is_empty():
		return
	var strWas: String = strCode
	var bolIn: bool = enmState == State.IN
	_stop("")
	if bolIn:
		nodServer.leave_live(strWas)


func is_in() -> bool:
	return enmState == State.IN


func _stop(strWhy: String) -> void:
	_intVisit += 1
	_close()
	_enmStep = Step.RESTING
	_fltWait = 0.0
	strCode = ""
	strHostName = ""
	intNumber = 0
	_strRoom = ""
	_intLast = 0
	dicOthers.clear()
	_change(State.OUT, strWhy)


func _change(enmNow: State, strWhy: String) -> void:
	if enmNow == enmState and strWhy == strTrouble:
		return
	enmState = enmNow
	strTrouble = strWhy
	changed.emit()


func _close() -> void:
	_objHttp.close()
	_strOpenTo = ""


## It didn't work this time.
func _trouble(strWhy: String, fltAgain: float = FLT_AGAIN) -> void:
	_close()
	_enmStep = Step.RESTING
	_fltWait = fltAgain
	_change(State.WAITING, strWhy)


func _process(fltDelta: float) -> void:
	if strCode.is_empty():
		return
	_fltWait -= fltDelta
	if _enmStep == Step.RESTING:
		if _fltWait <= 0.0:
			_begin()
		return
	if _enmStep == Step.REGISTERING:
		return
	_fltTook += fltDelta
	_objHttp.poll()
	var enmNow: HTTPClient.Status = _objHttp.get_status()
	if enmNow in [HTTPClient.STATUS_DISCONNECTED, HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_TLS_HANDSHAKE_ERROR]:
		_broken(enmNow)
	elif _fltTook > FLT_TIMEOUT:
		_trouble("The server took too long to answer.")
	elif _enmStep == Step.CONNECTING and enmNow == HTTPClient.STATUS_CONNECTED:
		_ask()
	elif _enmStep == Step.ASKING and enmNow in [HTTPClient.STATUS_BODY, HTTPClient.STATUS_CONNECTED]:
		_bytBody.clear()
		_enmStep = Step.READING
	if _enmStep == Step.READING:
		_read()


func _broken(enmNow: HTTPClient.Status) -> void:
	if _enmStep == Step.READING and not _objHttp.is_response_chunked() and _objHttp.get_response_body_length() == _bytBody.size() and not _bytBody.is_empty():
		_answer() # (All of it is here; the server only doesn't keep the connection.)
		return
	if not _bolFresh: # The server had closed the one kept from before.
		_connect()
		return
	match enmNow:
		HTTPClient.STATUS_CANT_RESOLVE:
			_trouble("There is no server at that address.")
		HTTPClient.STATUS_TLS_HANDSHAKE_ERROR:
			_trouble("The server has no valid https certificate.")
		_:
			_trouble("Couldn't reach the server.")


## The next message: the player has to be known there first.
func _begin() -> void:
	_fltWait = fltEvery
	_fltTook = 0.0
	if nodServer.strUrl.is_empty():
		_stop("No server is set.")
		return
	if not nodServer.bolRegistered:
		_enmStep = Step.REGISTERING
		var intVisit: int = _intVisit
		var dicAnswer: Dictionary = await nodServer.register()
		if intVisit != _intVisit:
			return
		if not dicAnswer.ok:
			_trouble(str(dicAnswer.error))
			return
		_fltTook = 0.0
	var bytSay: PackedByteArray = cbSay.call() if cbSay.is_valid() else PackedByteArray()
	if bytSay.size() > INT_MOST_SAID:
		push_error("LiveRoom: cbSay gave more than %d bytes" % INT_MOST_SAID)
		bytSay = PackedByteArray()
	_strMessage = JSON.stringify({"info": strInfo.left(INT_MOST_INFO), "data": Marshalls.raw_to_base64(bytSay) if not bytSay.is_empty() else "", "room": _strRoom, "after": _intLast})
	if _strOpenTo == nodServer.strUrl and _objHttp.get_status() == HTTPClient.STATUS_CONNECTED:
		_bolFresh = false
		_ask()
	else:
		_connect()


func _connect() -> void:
	_close()
	_bolFresh = true
	_enmStep = Step.CONNECTING
	var bolSafe: bool = nodServer.strUrl.begins_with("https://")
	var strHost: String = nodServer.strUrl.get_slice("://", 1).get_slice("/", 0)
	var intPort: int = 443 if bolSafe else 80
	var intColon: int = strHost.rfind(":")
	if intColon > strHost.rfind("]"): # (An IPv6 address has colons between square brackets.)
		intPort = int(strHost.substr(intColon + 1))
		strHost = strHost.left(intColon)
	var enmError: Error = _objHttp.connect_to_host(strHost.trim_prefix("[").trim_suffix("]"), intPort, TLSOptions.client() if bolSafe else null)
	if enmError != OK:
		_trouble("The server's address doesn't work (%s)." % error_string(enmError))
		return
	_strOpenTo = nodServer.strUrl


func _ask() -> void:
	var strWhole: String = nodServer.strUrl.get_slice("://", 1)
	var intSlash: int = strWhole.find("/")
	var strPath: String = "%s/api/%s/live/%s" % [strWhole.substr(intSlash) if intSlash >= 0 else "", nodServer.strGame, strCode]
	var enmError: Error = _objHttp.request(HTTPClient.METHOD_POST, strPath, PackedStringArray(["Accept: application/json", "Content-Type: application/json", "X-Player-Key: " + nodServer.strKey]), _strMessage)
	if enmError == OK:
		_enmStep = Step.ASKING
	elif _bolFresh:
		_trouble("Couldn't reach the server.")
	else:
		_connect()


func _read() -> void:
	while _objHttp.get_status() == HTTPClient.STATUS_BODY:
		var bytMore: PackedByteArray = _objHttp.read_response_body_chunk()
		if bytMore.is_empty():
			_objHttp.poll()
			if _objHttp.get_status() == HTTPClient.STATUS_BODY:
				return # The rest is still on its way.
			break
		_bytBody.append_array(bytMore)
		if _bytBody.size() > INT_MOST_BODY:
			_trouble("That is not a NoisyServer.")
			return
	if _objHttp.get_status() == HTTPClient.STATUS_CONNECTED or _objHttp.get_status() == HTTPClient.STATUS_DISCONNECTED:
		_answer()


func _answer() -> void:
	var intCode: int = _objHttp.get_response_code()
	_enmStep = Step.RESTING
	var varData: Variant = JSON.parse_string(_bytBody.get_string_from_utf8()) if not _bytBody.is_empty() else null
	var dicData: Dictionary = varData if varData is Dictionary else {}
	if intCode == 200 and dicData.get("room") is String and dicData.get("last") is float and dicData.get("number") is float and dicData.get("others") is Array:
		_hear(dicData)
		return
	var strError: String = str(dicData.get("error", ""))
	match intCode:
		401:
			nodServer.bolRegistered = false
			_trouble("The server is getting to know you again.", 0.5)
		409: # The one whose room it is hasn't opened it.
			dicOthers.clear()
			_strRoom = ""
			_trouble(strError if not strError.is_empty() else "They aren't there right now.")
		429:
			_trouble("Too many requests. It tries again soon.", FLT_TOO_OFTEN)
		403, 410:
			_stop(strError)
		404, 405:
			_stop(strError if not strError.is_empty() else "That server can't do this yet: it needs the newest NoisyServer.")
		_:
			if intCode >= 300 and intCode < 400:
				_stop("The server has moved. Try its address with https:// in front.")
			else:
				_trouble(strError if not strError.is_empty() else "The server said %d." % intCode)


func _hear(dicData: Dictionary) -> void:
	_strRoom = dicData.room
	_intLast = int(dicData.last)
	intNumber = int(dicData.number)
	var bolNew: bool = false
	var strHost: String = NoisyServer.clean_name(str(dicData.get("hostName", "")))
	if strHost != strHostName:
		strHostName = strHost
		bolNew = true
	var dicSaid: Dictionary[int, Array] = {}
	var intHere: Array[int] = []
	for varOther: Variant in dicData.others:
		var dicOther: Dictionary = varOther if varOther is Dictionary else {}
		if not dicOther.get("number") is float:
			continue
		var intOther: int = int(dicOther.number)
		intHere.append(intOther)
		var dicWas: Dictionary = dicOthers.get(intOther, {"info": ""})
		var dicNow: Dictionary = {"name": NoisyServer.clean_name(str(dicOther.get("name", ""))), "host": dicOther.get("host") == true, "info": str(dicOther.info) if dicOther.get("info") is String else str(dicWas.info)}
		if dicNow != dicWas:
			dicOthers[intOther] = dicNow
			bolNew = true
		var arrData: Array[PackedByteArray] = []
		if dicOther.get("data") is Array:
			for varOne: Variant in dicOther.data:
				if varOne is String and not (varOne as String).is_empty():
					arrData.append(Marshalls.base64_to_raw(varOne))
		if not arrData.is_empty():
			dicSaid[intOther] = arrData
	for intOther: int in dicOthers.keys():
		if not intHere.has(intOther):
			dicOthers.erase(intOther)
			bolNew = true
	var intVisit: int = _intVisit
	said.emit()
	if enmState != State.IN or bolNew:
		enmState = State.IN
		strTrouble = ""
		changed.emit()
	for intOther: int in dicSaid:
		if intVisit != _intVisit: # (Somebody who listens left the room.)
			return
		var arrOf: Array[PackedByteArray] = []
		arrOf.assign(dicSaid[intOther])
		heard.emit(intOther, arrOf)
