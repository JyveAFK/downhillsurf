class_name NoisyServer
extends Node
## Talks to a NoisyServer (JyveAFK/NoisyServer), where players share things such as ghost laps with a 5-character
## share code. The same server and code can serve several games. After XRCouch's RoomServer.
##
## Drop it in: a Node, with strGame set to the game's name in the server's Games setting. Set strUrl, and for sharing
## things of your own also strKey (new_key(), made once and kept secret) and strCode (new_code()). Nothing is sent before
## you call something. fetch_list() and fetch_entry() need only somebody's share code, and fetch_files() and download_file() (what
## the server's owner offers to all) nothing at all; the rest registers the player first.
## It works while the game is paused. The master copy is godot/noisy_server.gd in JyveAFK/NoisyServer: fix it there.
##
## Every call returns a Dictionary with ok (bool), and either what is said at the call or error (text for the player).

const FLT_TIMEOUT: float = 15.0
## No I, O, 0 or 1, as on the server.
const STR_LETTERS: String = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const INT_CODE: int = 5
const INT_MOST_NAME: int = 24
## The most that is downloaded at once (bytes), and the largest file (download_file()).
const INT_MOST_BODY: int = 8 * 1024 * 1024
const INT_MOST_FILE: int = 256 * 1024 * 1024
## A download that stands still for this long has failed (s).
const FLT_STALLED: float = 30.0

## The server knows the player now. The code is another than strCode was if somebody already had that one.
signal registered(strCodeNow: String)

@export var strGame: String = ""

var strUrl: String = "":
	set(strNew):
		if strNew != strUrl:
			bolRegistered = false
		strUrl = strNew
var strKey: String = ""
var strCode: String = ""
## What friends see.
var strName: String = "":
	set(strNew):
		if strNew != strName:
			bolRegistered = false # The next call tells the server.
		strName = strNew
var bolRegistered: bool = false
var _nodDownload: HTTPRequest = null


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


static func new_key() -> String:
	return Crypto.new().generate_random_bytes(32).hex_encode()


static func new_code() -> String:
	var strNew: String = ""
	for intByte: int in Crypto.new().generate_random_bytes(INT_CODE):
		strNew += STR_LETTERS[intByte % STR_LETTERS.length()]
	return strNew


## A share code as typed, in capitals, or "" if it can't be one.
static func clean_code(strTyped: String) -> String:
	var strClean: String = strTyped.strip_edges().to_upper()
	if strClean.length() != INT_CODE:
		return ""
	for strLetter: String in strClean:
		if not STR_LETTERS.contains(strLetter):
			return ""
	return strClean


## An address as typed, ready to use, or "" if it can't be one. Without http:// or https:// in front it gets https://, or
## http:// for a computer at home (localhost, 192.168...).
static func clean_url(strTyped: String) -> String:
	var strClean: String = strTyped.strip_edges()
	if strClean.is_empty() or strClean.contains(" "):
		return ""
	if not strClean.contains("://"):
		strClean = ("http://" if is_at_home(strClean) else "https://") + strClean
	var bolGood: bool = strClean.begins_with("http://") or strClean.begins_with("https://")
	return strClean.trim_suffix("/") if bolGood and not strClean.get_slice("://", 1).is_empty() else ""


static func is_at_home(strAddress: String) -> bool:
	var strHost: String = strAddress.get_slice("://", 1) if strAddress.contains("://") else strAddress
	strHost = strHost.get_slice("/", 0).get_slice(":", 0).to_lower()
	if strHost == "localhost" or strHost.ends_with(".local"):
		return true
	var arrParts: PackedStringArray = strHost.split(".")
	if arrParts.size() != 4 or not strHost.is_valid_ip_address():
		return false
	return arrParts[0] in ["10", "127"] or (arrParts[0] == "192" and arrParts[1] == "168") or (arrParts[0] == "172" and int(arrParts[1]) >= 16 and int(arrParts[1]) <= 31)


## Whether there is a NoisyServer at strUrl that has this game.
func check() -> Dictionary:
	var dicAnswer: Dictionary = await _ask(HTTPClient.METHOD_GET, "health")
	if not dicAnswer.ok:
		return dicAnswer
	var varGames: Variant = (dicAnswer.data as Dictionary).get("games")
	if not varGames is Array:
		return {"ok": false, "error": "That is not a NoisyServer."}
	if not (varGames as Array).has(strGame):
		return {"ok": false, "error": "That server doesn't have %s in its Games setting." % strGame}
	return {"ok": true}


## Tells the server who the player is. The other calls do this by themselves.
func register() -> Dictionary:
	if bolRegistered:
		return {"ok": true}
	var strSaid: String = strName
	var dicAnswer: Dictionary = await _ask(HTTPClient.METHOD_POST, "players/register", {"shareCode": strCode, "name": strSaid}, true)
	if not dicAnswer.ok:
		return dicAnswer
	var strGiven: String = clean_code(str((dicAnswer.data as Dictionary).get("shareCode", "")))
	if strGiven.is_empty():
		return {"ok": false, "error": "That is not a NoisyServer."}
	strCode = strGiven
	bolRegistered = strSaid == strName # (It may have been changed meanwhile.)
	registered.emit(strCode)
	return {"ok": true}


## Puts something of the player's own there, in place of what was in that slot of that board. Boards and slots are up to
## 64 lower-case letters, digits, _ or -. strInfo (up to 2000 characters) comes with the list, bytData only by itself.
func put_entry(strKind: String, strBoard: String, strSlot: String, fltScore: float, strInfo: String, bytData: PackedByteArray) -> Dictionary:
	return await _ask_as_player(HTTPClient.METHOD_PUT, "%s/%s/mine/%s/%s" % [strGame, strKind, strBoard, strSlot], {"score": fltScore, "info": strInfo, "data": Marshalls.raw_to_base64(bytData)})


## Takes away everything of this kind that the player has there, in this game.
func remove_all(strKind: String) -> Dictionary:
	return await _ask_as_player(HTTPClient.METHOD_DELETE, "%s/%s/mine" % [strGame, strKind])


## Shares what the player has in this game: code, and secondsLeft until it stops working (-1 if it always works). In a game
## in the server's ShareHours setting the time starts again, with the same code if that still worked and else a new one.
## There, this is the only code that works, not strCode.
func share() -> Dictionary:
	var dicAnswer: Dictionary = await _ask_as_player(HTTPClient.METHOD_POST, "%s/share" % strGame)
	if not dicAnswer.ok:
		return dicAnswer
	var dicData: Dictionary = dicAnswer.data
	var strGiven: String = clean_code(str(dicData.get("shareCode", "")))
	if strGiven.is_empty():
		return {"ok": false, "error": "That is not a NoisyServer."}
	return {"ok": true, "code": strGiven, "secondsLeft": int(dicData.secondsLeft) if dicData.get("secondsLeft") is float else -1}


## As fetch_list(), of what the player has there. It needs no share code.
func fetch_my_list(strKind: String, strBoard: String) -> Dictionary:
	return _as_list(await _ask_as_player(HTTPClient.METHOD_GET, "%s/%s/mine?board=%s" % [strGame, strKind, strBoard.uri_encode()]))


## As fetch_entry(), of the player's own.
func fetch_my_entry(strKind: String, strBoard: String, strSlot: String) -> Dictionary:
	return _as_entry(await _ask_as_player(HTTPClient.METHOD_GET, "%s/%s/mine/%s/%s" % [strGame, strKind, strBoard.uri_encode(), strSlot.uri_encode()]))


## What somebody shares on a board: name, and entries, an Array of {board, slot, score, info, bytes, updatedAt}.
func fetch_list(strKind: String, strCodeOf: String, strBoard: String) -> Dictionary:
	return _as_list(await _ask(HTTPClient.METHOD_GET, "%s/%s/shared/%s?board=%s" % [strGame, strKind, strCodeOf.uri_encode(), strBoard.uri_encode()]))


static func _as_list(dicAnswer: Dictionary) -> Dictionary:
	if not dicAnswer.ok:
		return dicAnswer
	var dicData: Dictionary = dicAnswer.data
	if not dicData.get("entries") is Array:
		return {"ok": false, "error": "That is not a NoisyServer."}
	var arrEntries: Array[Dictionary] = []
	for varEntry: Variant in dicData.entries:
		if varEntry is Dictionary and (varEntry as Dictionary).get("slot") is String and (varEntry as Dictionary).get("score") is float and (varEntry as Dictionary).get("info") is String:
			arrEntries.append(varEntry)
	return {"ok": true, "name": clean_name(str(dicData.get("name", ""))), "entries": arrEntries}


## One of those with its data: name, score, info and data (PackedByteArray).
func fetch_entry(strKind: String, strCodeOf: String, strBoard: String, strSlot: String) -> Dictionary:
	return _as_entry(await _ask(HTTPClient.METHOD_GET, "%s/%s/shared/%s/%s/%s" % [strGame, strKind, strCodeOf.uri_encode(), strBoard.uri_encode(), strSlot.uri_encode()]))


static func _as_entry(dicAnswer: Dictionary) -> Dictionary:
	if not dicAnswer.ok:
		return dicAnswer
	var dicData: Dictionary = dicAnswer.data
	if not (dicData.get("score") is float and dicData.get("info") is String and dicData.get("data") is String):
		return {"ok": false, "error": "That is not a NoisyServer."}
	return {"ok": true, "name": clean_name(str(dicData.get("name", ""))), "score": dicData.score, "info": dicData.info, "data": Marshalls.base64_to_raw(str(dicData.data))}


## The files of this kind that the server's owner offers to everyone, such as maps: files, an Array of {name, bytes, hash (SHA-256),
## updatedAt, info}. The info is text the owner put there with it, "" without.
func fetch_files(strKind: String) -> Dictionary:
	var dicAnswer: Dictionary = await _ask(HTTPClient.METHOD_GET, "%s/files/%s" % [strGame, strKind])
	if not dicAnswer.ok:
		if int(dicAnswer.get("code", 0)) == 404 and not dicAnswer.get("told", false):
			dicAnswer.error = "That server is too old to have files."
		return dicAnswer
	var dicData: Dictionary = dicAnswer.data
	if not dicData.get("files") is Array:
		return {"ok": false, "error": "That is not a NoisyServer."}
	var arrFiles: Array[Dictionary] = []
	for varFile: Variant in dicData.files:
		if varFile is Dictionary and (varFile as Dictionary).get("name") is String and (varFile as Dictionary).get("bytes") is float and (varFile as Dictionary).get("hash") is String and (varFile as Dictionary).get("info") is String:
			arrFiles.append(varFile)
	return {"ok": true, "files": arrFiles}


## Where one of them can be had, for a browser too: it saves the file.
func file_url(strKind: String, strFile: String) -> String:
	return "%s/api/%s/files/%s/%s" % [strUrl, strGame, strKind, strFile.uri_encode()]


## Fetches one of those (an entry of fetch_files()) to strPath, which is only touched once all of it has come as it should be.
## cbProgress, if there is one, gets the share that is there, 0 to 1. One at a time; stop_download() ends it.
func download_file(strKind: String, dicFile: Dictionary, strPath: String, cbProgress: Callable = Callable()) -> Dictionary:
	if _nodDownload != null:
		return {"ok": false, "error": "Another download is still going."}
	if strUrl.is_empty():
		return {"ok": false, "error": "No server is set."}
	if float(dicFile.bytes) > float(INT_MOST_FILE):
		return {"ok": false, "error": "That file is too big."}
	var strPart: String = strPath + ".part"
	var nodAsk: HTTPRequest = HTTPRequest.new()
	nodAsk.body_size_limit = INT_MOST_FILE
	nodAsk.download_chunk_size = 1024 * 1024
	nodAsk.max_redirects = 0
	nodAsk.download_file = strPart
	add_child(nodAsk)
	_nodDownload = nodAsk
	var arrAnswer: Array = []
	nodAsk.request_completed.connect(func(intResult: int, intCode: int, _arrHeaders: PackedStringArray, _bytBody: PackedByteArray) -> void:
		arrAnswer.append_array([intResult, intCode]))
	var strWrong: String = ""
	var enmError: Error = nodAsk.request(file_url(strKind, str(dicFile.name)))
	if enmError != OK:
		strWrong = "The server's address doesn't work (%s)." % error_string(enmError)
	var intHad: int = 0
	var intMoved: int = Time.get_ticks_msec()
	while strWrong.is_empty() and arrAnswer.is_empty():
		await get_tree().process_frame
		if _nodDownload != nodAsk:
			strWrong = "Stopped."
		elif nodAsk.get_downloaded_bytes() != intHad:
			intHad = nodAsk.get_downloaded_bytes()
			intMoved = Time.get_ticks_msec()
			if cbProgress.is_valid():
				cbProgress.call(clampf(float(intHad) / maxf(float(dicFile.bytes), 1.0), 0.0, 1.0))
		elif float(Time.get_ticks_msec() - intMoved) > FLT_STALLED * 1000.0:
			strWrong = _why(HTTPRequest.RESULT_TIMEOUT)
	nodAsk.cancel_request() # (Closes the file.)
	nodAsk.queue_free()
	if _nodDownload == nodAsk:
		_nodDownload = null
	if strWrong.is_empty():
		if int(arrAnswer[0]) != HTTPRequest.RESULT_SUCCESS:
			strWrong = _why(int(arrAnswer[0]))
		elif int(arrAnswer[1]) != 200:
			strWrong = {404: "That file isn't on the server any more.", 429: "Too many downloads. Try again in an hour."}.get(int(arrAnswer[1]), "The server said %d." % int(arrAnswer[1]))
		elif FileAccess.get_sha256(strPart) != str(dicFile.hash):
			strWrong = "The file came damaged, or has just changed on the server. Try again."
		else:
			enmError = DirAccess.rename_absolute(strPart, strPath)
			if enmError != OK:
				strWrong = "The file could not be kept (%s)." % error_string(enmError)
	if not strWrong.is_empty():
		if FileAccess.file_exists(strPart):
			DirAccess.remove_absolute(strPart)
		return {"ok": false, "error": strWrong}
	return {"ok": true}


func is_downloading() -> bool:
	return _nodDownload != null


func stop_download() -> void:
	_nodDownload = null


## Out of the live room of whoever has this code (see LiveRoom).
func leave_live(strCodeOf: String) -> Dictionary:
	return await _ask_as_player(HTTPClient.METHOD_DELETE, "%s/live/%s" % [strGame, strCodeOf.uri_encode()])


## A name in one line, and not too long.
static func clean_name(strAny: String) -> String:
	var strClean: String = ""
	for strLetter: String in strAny:
		if strLetter.unicode_at(0) >= 32 and strLetter.unicode_at(0) != 127:
			strClean += strLetter
	return strClean.strip_edges().left(INT_MOST_NAME).strip_edges()


## Registers first if that is still to do, and once more if the server has forgotten the player.
func _ask_as_player(enmMethod: HTTPClient.Method, strPath: String, varBody: Variant = null) -> Dictionary:
	var dicAnswer: Dictionary = {}
	for intTry: int in 2:
		var dicKnown: Dictionary = await register()
		if not dicKnown.ok:
			return dicKnown
		dicAnswer = await _ask(enmMethod, strPath, varBody, true)
		if int(dicAnswer.get("code", 0)) != 401:
			break
		bolRegistered = false
	return dicAnswer


## Gives back ok, code (the HTTP status) and data (a Dictionary), or ok false, error, and code if there was an answer.
func _ask(enmMethod: HTTPClient.Method, strPath: String, varBody: Variant = null, bolWithKey: bool = false) -> Dictionary:
	if strUrl.is_empty():
		return {"ok": false, "error": "No server is set."}
	var arrHeaders: PackedStringArray = PackedStringArray(["Accept: application/json"])
	if varBody != null:
		arrHeaders.append("Content-Type: application/json")
	if bolWithKey:
		arrHeaders.append("X-Player-Key: " + strKey)
	var nodAsk: HTTPRequest = HTTPRequest.new()
	nodAsk.timeout = FLT_TIMEOUT
	nodAsk.body_size_limit = INT_MOST_BODY
	nodAsk.max_redirects = 0 # The key must not go to another server.
	add_child(nodAsk)
	var enmError: Error = nodAsk.request("%s/api/%s" % [strUrl, strPath], arrHeaders, enmMethod, JSON.stringify(varBody, "", true, true) if varBody != null else "")
	if enmError != OK:
		nodAsk.queue_free()
		return {"ok": false, "error": "The server's address doesn't work (%s)." % error_string(enmError)}
	var arrAnswer: Array = await nodAsk.request_completed
	nodAsk.queue_free()
	var intResult: int = arrAnswer[0]
	var intCode: int = arrAnswer[1]
	if intResult != HTTPRequest.RESULT_SUCCESS:
		return {"ok": false, "error": _why(intResult)}
	var varData: Variant = JSON.parse_string((arrAnswer[3] as PackedByteArray).get_string_from_utf8()) if not (arrAnswer[3] as PackedByteArray).is_empty() else null
	var dicData: Dictionary = varData if varData is Dictionary else {}
	if intCode >= 200 and intCode < 300:
		return {"ok": true, "code": intCode, "data": dicData}
	var strError: String = str(dicData.get("error", ""))
	if intCode == 429 and strError.is_empty():
		strError = "Too many requests. Try again in a minute."
	elif intCode >= 300 and intCode < 400:
		strError = "The server has moved. Try its address with https:// in front."
	# (told: the server itself said why.)
	return {"ok": false, "code": intCode, "told": not strError.is_empty(), "error": strError if not strError.is_empty() else "The server said %d." % intCode}


static func _why(intResult: int) -> String:
	match intResult:
		HTTPRequest.RESULT_CANT_RESOLVE:
			return "There is no server at that address."
		HTTPRequest.RESULT_CANT_CONNECT, HTTPRequest.RESULT_CONNECTION_ERROR:
			return "Couldn't connect to the server. Is it running?"
		HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
			return "The server has no valid https certificate."
		HTTPRequest.RESULT_TIMEOUT:
			return "The server took too long to answer."
		HTTPRequest.RESULT_REDIRECT_LIMIT_REACHED:
			return "The server has moved. Try its address with https:// in front."
	return "The connection to the server failed (%d)." % intResult
