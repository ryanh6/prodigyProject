class_name PortMapper
extends RefCounted
## Asks the home router (UPnP) to forward the host's UDP port, so guests outside the house can
## connect without anyone touching router settings. Many routers allow it, some don't (and
## carrier-grade NAT never does), so failing is normal: the lobby still works on the same network.
## Discovery blocks for a couple of seconds, so it runs on a thread.

var succeeded: bool = false
var external_address: String = ""
var _thread: Thread
var _port: int = 0
var _upnp: UPNP


## Starts mapping `port` in the background. Does nothing in headless runs (tests).
func map(port: int) -> void:
	if DisplayServer.get_name() == "headless" or _thread != null:
		return
	_port = port
	_thread = Thread.new()
	_thread.start(_work)


func _work() -> void:
	var upnp := UPNP.new()
	if upnp.discover(2000) != UPNP.UPNP_RESULT_SUCCESS or upnp.get_gateway() == null or not upnp.get_gateway().is_valid_gateway():
		return
	if upnp.add_port_mapping(_port, _port, "Card Chess", "UDP", 3600) != UPNP.UPNP_RESULT_SUCCESS:
		return
	_upnp = upnp
	external_address = upnp.query_external_address()
	succeeded = true


## Removes the forward again (call when the lobby closes).
func unmap() -> void:
	if _thread != null:
		_thread.wait_to_finish()   # the lookup is short; this only waits if it is still running
		_thread = null
	if _upnp != null:
		_upnp.delete_port_mapping(_port, "UDP")
		_upnp = null
	succeeded = false
