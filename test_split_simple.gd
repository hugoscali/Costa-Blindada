extends SceneTree

var failures: int = 0


func check(cond: bool, msg: String) -> void:
	if cond:
		print("  OK  ", msg)
	else:
		failures += 1
		print("  FAIL  ", msg)


func find_mirror(main: Node, oid: int) -> Dictionary:
	for entry in main._mirrors:
		if int(entry.get("oid", -1)) == oid:
			return entry
	return {}


func _init() -> void:
	var main: Node = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	main._start_split_game()
	await process_frame
	await process_frame

	# Los avatares son el otro cambio de lookup: cada mitad debe ocultar
	# solamente el avatar del jugador que mira esa mitad.
	main._split_scan_new_nodes()
	main._update_split_mirrors()
	main._split_hide_own_avatar()
	check(main.player_avatars.size() == 2, "hay dos avatares")
	for s in main.player_avatars.size():
		var av: Dictionary = main.player_avatars[s]
		for n_v in [av.get("base"), av.get("turret")]:
			if n_v == null or not is_instance_valid(n_v):
				check(false, "avatar %d tiene nodos válidos" % s)
				continue
			var n := n_v as Node3D
			var mi_v: Variant = main._mirror_of.get(n.get_instance_id())
			check(mi_v != null, "%s tiene lookup por instance_id" % n.name)
			if mi_v == null:
				continue
			var mi: Dictionary = mi_v
			var c1 := mi.get("c1") as Node3D
			var c2 := mi.get("c2") as Node3D
			check(c1 != null and c2 != null, "%s tiene copias A/B" % n.name)
			if c1 != null and c2 != null:
				check(c1.visible == (s != 0), "%s oculta el propio J1 en A" % n.name)
				check(c2.visible == (s != 1), "%s oculta el propio J2 en B" % n.name)

	# Una bala marcada usa el camino liviano y no duplica su subárbol.
	var p: MeshInstance3D = main._create_projectile(0.35, Color(1, 1, 0.3))
	p.name = "TestSimpleProjectile"
	p.position = Vector3(3, 4, 5)
	p.rotation = Vector3(0.1, 0.2, 0.3)
	p.scale = Vector3(1.2, 1.3, 1.4)
	main.add_child(p)
	# Un segundo espejo vivo demuestra que la compactación no descarta Entries.
	var live: MeshInstance3D = main._create_projectile(0.35, Color(1, 1, 0.3))
	live.name = "TestLiveProjectile"
	live.position = Vector3(-3, 4, 5)
	main.add_child(live)
	await process_frame
	await process_frame

	var oid: int = p.get_instance_id()
	var live_oid: int = live.get_instance_id()
	var mi: Dictionary = find_mirror(main, oid)
	var live_mi: Dictionary = find_mirror(main, live_oid)
	check(not mi.is_empty(), "el proyectil tiene espejo")
	check(not live_mi.is_empty(), "el segundo proyectil tiene espejo")
	if mi.is_empty() or live_mi.is_empty():
		print("  RESULTADO: %d fallos" % failures)
		quit(1)
		return
	check(bool(mi.get("simple", false)), "usa el camino liviano")
	var c1: MeshInstance3D = mi.get("c1") as MeshInstance3D
	var c2: MeshInstance3D = mi.get("c2") as MeshInstance3D
	var live_c1: Node3D = live_mi.get("c1") as Node3D
	var live_c2: Node3D = live_mi.get("c2") as Node3D
	check(c1 != null and c2 != null, "hay dos copias MeshInstance3D")
	if c1 != null and c2 != null:
		check(c1.mesh == p.mesh and c2.mesh == p.mesh, "comparten la malla")
		check(c1.material_override == p.material_override and c2.material_override == p.material_override, "comparten el material")
		check(c1.transform == p.transform and c2.transform == p.transform, "copian el transform inicial")
		check(c1.get_child_count() == 0 and c2.get_child_count() == 0, "no crean hijos innecesarios")

	p.position = Vector3(8, 9, 10)
	p.rotation = Vector3(0.4, 0.5, 0.6)
	p.scale = Vector3(0.8, 0.9, 1.0)
	p.visible = false
	main._update_split_mirrors()
	check(c1.transform == p.transform and c2.transform == p.transform, "sincronizan transform")
	check(not c1.visible and not c2.visible, "sincronizan visibilidad")

	# El camino completo sigue duplicando hijos y silenciando su audio.
	var full := Node3D.new()
	full.name = "TestFullAudio"
	var audio := AudioStreamPlayer3D.new()
	audio.name = "AudioStreamPlayer3D"
	audio.volume_db = 0.0
	full.add_child(audio)
	main.add_child(full)
	var plain := MeshInstance3D.new()
	plain.name = "TestPlainMesh"
	plain.mesh = SphereMesh.new()
	main.add_child(plain)
	await process_frame
	await process_frame
	var full_mi: Dictionary = find_mirror(main, full.get_instance_id())
	var plain_mi: Dictionary = find_mirror(main, plain.get_instance_id())
	check(not full_mi.is_empty() and not bool(full_mi.get("simple", true)), "un nodo sin meta usa el camino completo")
	check(not plain_mi.is_empty() and not bool(plain_mi.get("simple", true)), "una malla sin meta usa el camino completo")
	if not full_mi.is_empty():
		var full_c1 := full_mi.get("c1") as Node3D
		var full_c2 := full_mi.get("c2") as Node3D
		if full_c1 != null and full_c2 != null:
			var a1 := full_c1.get_node_or_null("AudioStreamPlayer3D") as AudioStreamPlayer3D
			var a2 := full_c2.get_node_or_null("AudioStreamPlayer3D") as AudioStreamPlayer3D
			check(a1 != null and a2 != null, "el audio se duplica en ambas mitades")
			if a1 != null and a2 != null:
				check(is_equal_approx(a1.volume_db, -80.0) and is_equal_approx(a2.volume_db, -80.0), "las copias silencian el audio")
				check(is_equal_approx(audio.volume_db, 0.0), "el audio original no se modifica")

	# Reproducir el camino real de borrado: queue_free + frames + compactación.
	p.queue_free()
	await process_frame
	await process_frame
	main._update_split_mirrors()
	await process_frame
	await process_frame
	check(not main._mirror_of.has(oid), "liberan el lookup al morir el original")
	check(find_mirror(main, oid).is_empty(), "salen de _mirrors al morir el original")
	check(not is_instance_valid(c1) and not is_instance_valid(c2), "liberan las copias del original muerto")
	check(main._mirror_of.has(live_oid), "conservan el lookup del espejo vivo")
	var live_after: Dictionary = find_mirror(main, live_oid)
	check(not live_after.is_empty(), "conservan la entrada del espejo vivo")
	if not live_after.is_empty():
		check(is_instance_valid(live_after.get("c1")) and is_instance_valid(live_after.get("c2")), "las copias del espejo vivo siguen válidas")
	check(main._mirrors.size() == main._mirror_of.size(), "lookup y lista quedan sincronizados")

	print("  RESULTADO: %d fallos" % failures)
	main._teardown_split()
	await process_frame
	quit(0 if failures == 0 else 1)
