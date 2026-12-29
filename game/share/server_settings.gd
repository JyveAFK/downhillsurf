class_name ServerSettings
extends Resource
## The NoisyServer the game is exported with. Fill it in in res://server_settings.tres: click
## that file in the editor and type the address in the Inspector.

## The server for riding with friends, such as https://games.example.com, for every player who
## has not typed another one on the Friends card. A game in a browser needs one with https.
@export var address: String = ""
