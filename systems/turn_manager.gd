extends Node
class_name TurnManager

## Owns the week counter and runs the end-of-turn pipeline:
## modifiers/weather -> scheduled cards -> enemy AI -> movement -> combat
## -> resupply -> territory/sieges -> card draw -> city income -> cleanup.

var week: int = 0
var game_paused: bool = false
var s: GameServices

func setup(services: GameServices) -> void:
	s = services
	Events.game_over.connect(_on_game_over)

func _on_game_over(player_lost: bool, headline: String) -> void:
	if game_paused:
		return
	game_paused = true
	s.ui.show_game_over(player_lost, week, headline)
	get_tree().paused = true

func prepare_first_turn() -> void:
	_telegraph_attacks()
	_refresh_all_intents()

	var doctrine: Dictionary = s.card_manager.doctrine_offer()
	s.ui.card_ui.display_card(doctrine, -1)
	Events.decision_pending.emit(true)

# ── End-of-turn pipeline ──────────────────────────────────────────────────────

func advance_week() -> void:
	if game_paused or s.ui.decision_pending:
		return

	week += 1
	Events.week_advanced.emit(week)

	s.fow.clear_reveals()
	s.board.scrub_grid()
	_unfreeze_all()
	s.modifiers.tick(week)
	s.weather.on_week_tick()
	s.card_manager.check_pending(week)
	s.enemy_ai.run_turn()

	var starved: Array[Unit] = _resolve_all_movement()

	s.board.recent_death_hexes.clear()
	_resolve_all_combat()

	for unit: Unit in s.board.units:
		if is_instance_valid(unit):
			unit.process_resupply()

	s.control.weekly_update()
	s.control.update_isolation()
	s.board.check_sieges()

	_draw_and_show_card()

	for city: City in s.board.cities:
		if is_instance_valid(city):
			city.next_week()

	for dead: Unit in starved:
		if is_instance_valid(dead):
			Events.notify("%s ran out of supplies and disbanded." % dead.name)
			s.board.kill(dead)

	s.board.cull_dead()
	_check_coalition_defeated()

	_unfreeze_all()
	s.fow.update_fow()
	_telegraph_attacks()
	_refresh_all_intents()
	s.ui.on_week_finished()

func _check_coalition_defeated() -> void:
	if game_paused:
		return
	if not bool(s.board.state.get("coalition_landed", false)):
		return
	if bool(s.board.state.get("coalition_defeated", false)):
		return
	for u: Unit in s.board.units:
		if is_instance_valid(u) and u.team == 3:
			return
	s.board.state["coalition_defeated"] = true
	Events.game_over.emit(false,
		"The coalition expedition is destroyed. Their colours come down; the enemy sues for peace.")

func _draw_and_show_card() -> void:
	var card: Dictionary = s.card_manager.draw_daily_card(week)
	if card.is_empty():
		s.ui.card_ui.hide()
		return
	s.card_manager.resolve_drawn(card)
	s.ui.card_ui.display_card(card, _max_city_funds())
	Events.decision_pending.emit(str(card.get("type", "")) == "decision")

func _max_city_funds() -> int:
	var funds: int = 0
	for c: City in s.board.cities:
		if is_instance_valid(c) and c.team == 1:
			funds = maxi(funds, c.get_resources())
	return funds

func _telegraph_attacks() -> void:
	for unit: Unit in s.board.units:
		if not is_instance_valid(unit) or not unit.is_combatant() or unit.attack_comp == null:
			continue
		if unit.attack_comp.has_blind_order():
			continue
		if unit.attack_comp.target != null and is_instance_valid(unit.attack_comp.target):
			continue
		unit.attack_comp.acquire_target(s.grid)

func _refresh_all_intents() -> void:
	for unit: Unit in s.board.units:
		if is_instance_valid(unit):
			unit.refresh_intent()

func _unfreeze_all() -> void:
	for unit: Unit in s.board.units:
		if is_instance_valid(unit):
			unit.unfreeze()

# ── Movement ──────────────────────────────────────────────────────────────────

func _resolve_all_movement() -> Array[Unit]:
	var movers: Array[Unit] = _movement_order()
	var done: Dictionary = {}

	# Up to 3 passes so a column can step into hexes vacated the same turn.
	for _pass: int in range(3):
		var any_moved: bool = false
		for unit: Unit in movers:
			if not is_instance_valid(unit) or done.has(unit):
				continue
			if s.modifiers.is_movement_blocked(unit):
				done[unit] = true
				continue

			var before: Variant = unit.get_hex()
			unit.process_movement()

			if unit is Train:
				done[unit] = true
			elif unit.get_hex() != before:
				done[unit] = true
				any_moved = true
		if not any_moved:
			break

	var starved: Array[Unit] = []
	for unit: Unit in movers:
		if is_instance_valid(unit) and unit.next_week():
			starved.append(unit)
	return starved

func _movement_order() -> Array[Unit]:
	var player_manual: Array[Unit] = []
	var player_auto: Array[Unit] = []
	var others: Array[Unit] = []

	for unit: Unit in s.board.units:
		if not is_instance_valid(unit) or unit is City:
			continue
		if unit.team == 1:
			if unit.movement_comp.path.size() > 0:
				player_manual.append(unit)
			else:
				player_auto.append(unit)
		else:
			others.append(unit)

	return player_manual + player_auto + others

# ── Combat (simultaneous + Battleship blind fire) ─────────────────────────────

func _resolve_all_combat() -> void:
	var attacks: Array[Dictionary] = []
	var to_die: Array[Unit] = []

	for unit: Unit in s.board.units:
		if not is_instance_valid(unit) or not unit.is_combatant() or unit.attack_comp == null:
			continue
		if unit.attack_comp.has_blind_order():
			var hex: Vector2i = unit.attack_comp.consume_blind_order()
			attacks.append({ "attacker": unit, "hex": hex, "blind": true })
		else:
			var target: Unit = unit.get_attack_target()
			if target != null:
				attacks.append({ "attacker": unit, "target": target, "blind": false })

	for order: Dictionary in attacks:
		var attacker: Unit = order["attacker"]
		if not is_instance_valid(attacker) or attacker.get_hex() == null:
			continue

		if bool(order["blind"]):
			_resolve_blind_strike(attacker, order["hex"], to_die)
		else:
			_resolve_unit_strike(attacker, order["target"], to_die)

		if attacker.get_resources() <= 0 and not (attacker in to_die):
			to_die.append(attacker)

	for dead: Unit in to_die:
		if is_instance_valid(dead):
			s.board.kill(dead)

func _resolve_blind_strike(attacker: Unit, target_hex: Vector2i, to_die: Array[Unit]) -> void:
	var dist: int = int(s.board.HEX.axial_distance(attacker.get_hex(), target_hex))
	if dist > attacker.get_attack_range():
		return
	if dist > 1 and s.terrain.blocks_line_of_fire(attacker.get_hex(), target_hex):
		return

	var victim := s.grid.get_piece(target_hex) as Unit
	if victim != null and is_instance_valid(victim) and Sides.hostile(attacker.team, victim.team):
		var destroyed: bool = attacker.attack(victim)
		if destroyed:
			if victim is City:
				if dist == 1:
					(victim as City).capture(attacker.team)
			elif not (victim in to_die):
				to_die.append(victim)
				if attacker.team == 1:
					if victim.visible:
						Events.report("%s destroyed %s." % [attacker.name, victim.name])
					else:
						Events.report("Blind fire on %s confirmed an enemy unit destroyed." % str(target_hex))
	else:
		# Empty hex (or friendly) -> shot misses, still spends ammo cost if any
		attacker.attack(null)

	if s.rail_network.rail_hexes.has(target_hex):
		s.rail_network.break_rail_at(target_hex)

func _resolve_unit_strike(attacker: Unit, target: Unit, to_die: Array[Unit]) -> void:
	if not is_instance_valid(target):
		return

	if attacker.attack(target):
		if target is City:
			if int(s.board.HEX.axial_distance(attacker.get_hex(), target.get_hex())) == 1:
				(target as City).capture(attacker.team)
		elif not (target in to_die):
			to_die.append(target)
			if attacker.team == 1 or target.team == 1:
				Events.report("%s destroyed %s." % [attacker.name, target.name])

	var target_hex: Variant = target.get_hex()
	if target_hex != null and s.rail_network.rail_hexes.has(target_hex):
		s.rail_network.break_rail_at(target_hex)
