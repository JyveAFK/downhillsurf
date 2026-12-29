class_name FriendRiders
extends Node3D
## The friends on the road: a FriendRider for everyone on the same ride (see Friends). Main makes
## one of these with every road it builds.

var player: Rider
var props: PropSet
var town: Town
## By number in the ride.
var riders := {}

var _seen := {} # number -> when the last note that was used was taken


func _process(delta: float) -> void:
	for number: int in riders.keys():
		if not Friends.is_here(number):
			riders[number].queue_free()
			riders.erase(number)
			_seen.erase(number)
	for number: int in Friends.notes:
		if not Friends.is_here(number):
			continue
		var taken: float = Friends.notes[number][0]
		if _seen.get(number, -INF) == taken:
			continue
		_seen[number] = taken
		if not riders.has(number):
			_add(number)
		var gap := Friends.clock_gap(number)
		riders[number].friend_name = Friends.friend_name(number)
		riders[number].hear(Friends.notes[number][1], Friends.now() - gap - taken)
	for number: int in riders:
		riders[number].town_shift = town.position - town.true_origin
		riders[number].ride_on(delta)


func _add(number: int) -> void:
	var r := FriendRider.new()
	r.name = "Friend%d" % number
	add_child(r)
	r.be_like(player, props)
	r.set_colour(Friends.colour(number))
	riders[number] = r


## The host's rider, or null while they can't be seen.
func host() -> FriendRider:
	return riders.get(Friends.host_number())
