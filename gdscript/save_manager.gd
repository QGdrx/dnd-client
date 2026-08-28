extends Node2D

var Death_List = []

func is_unit_dead(ID : StringName) -> bool :
	for unit in Death_List:
		if unit == ID:
			return true
	return false
