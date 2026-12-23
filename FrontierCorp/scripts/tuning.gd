class_name Tuning
extends RefCounted
## 14.23: тонкая настройка зданий — НЕобязательная. Ручка 0..100 в окне здания (по умолчанию 50 — обычная работа, ×1.0).
## У каждого вида настройки (температура печи, обороты бура, pH химзавода…) своя «золотая зона»: в ней бонус
## (быстрее, лишний предмет, дольше горит топливо, сильнее турель, больше энергии). Где зона — в каждом мире своё:
## её ищут по индикатору эффективности, а после открытия «Тонкая настройка» она подсвечена.
## Крайние значения вредят: «холодно» — медленнее, «перегрев» — здание изнашивается.
## Правится: «Настройки → Тонкая настройка» (виды, бонусы, ширина зоны), параметр здания tune, модуль «Тонкая настройка».

static func cfg() -> Dictionary:
	return DB.setting("tuning", {})


static func kind_of(b) -> String:
	return str(b.p("tune", "")) if b != null and not b.type.begins_with("miner") else ""


static func kind(id: String) -> Dictionary:
	return cfg().get("kinds", {}).get(id, {})


static var _game = null


static func on() -> bool:
	if not bool(cfg().get("enabled", true)):
		return false
	return _game == null or _game.module("tuning")


static func value(b) -> float:
	return float(b.cfg.get("tune", cfg().get("neutral", 50.0)))


## Центр золотой зоны для вида в этом мире (меняется от зерна мира, но не у самой середины).
static func center(id: String) -> float:
	var c := cfg()
	var seed := 0
	if _game != null and _game.world != null:
		seed = int(_game.world.used_seed)
	var h := absi(hash("%s|%d" % [id, seed]))
	var lo := float(c.get("golden_min", 12.0))
	var hi := float(c.get("golden_max", 88.0))
	var nu := float(c.get("neutral", 50.0))
	var w := float(c.get("width", 12.0))
	var g := lo + float(h % 1000) / 1000.0 * (hi - lo)
	if absf(g - nu) < w:   # обычное положение ручки не должно давать бонус «даром»
		g = nu + (w if g >= nu else -w) * 1.2
	return clampf(g, lo, hi)


## Насколько попали в зону: 1 — в центре, 0 — вне зоны.
static func quality(b) -> float:
	var id := kind_of(b)
	if id == "" or not on():
		return 0.0
	var w := float(cfg().get("width", 12.0))
	return clampf(1.0 - absf(value(b) - center(id)) / maxf(1.0, w), 0.0, 1.0)


static func danger(b) -> bool:
	return kind_of(b) != "" and on() and value(b) >= float(cfg().get("danger", 92.0))


static func too_low(b) -> bool:
	return kind_of(b) != "" and on() and value(b) <= float(cfg().get("low", 8.0))


## Множитель для эффекта: speed, output (доля шанса лишнего), fuel, damage, supply.
static func k(b, effect: String) -> float:
	var id := kind_of(b)
	if id == "" or not on():
		return 1.0
	var c := cfg()
	var ef: Dictionary = kind(id).get("effects", {})
	var m := 1.0
	if ef.has(effect):
		m += float(ef[effect]) * quality(b)
	if effect in ["speed", "supply", "damage"]:
		if too_low(b):
			m *= 1.0 - float(c.get("low_pen", 0.25))
		elif danger(b):
			m *= 1.0 - float(c.get("danger_pen", 0.3))
	return m


## Шанс лишнего предмета за цикл.
static func extra_chance(b) -> float:
	return k(b, "output") - 1.0


## Перегрев: здание изнашивается (раз в секунду из factory).
static func wear(f, dt: float) -> void:
	if not on():
		return
	var dps := float(cfg().get("wear_dps", 4.0))
	for b in f.all.duplicate():
		if b.dead or kind_of(b) == "" or not b.cfg.has("tune"):
			continue
		if danger(b) and (b.active or b.beh == "turret"):
			f.damage(b, dps * dt)
			if randf() < 0.5:
				f.game.fx.puff(b.center() + Vector3(0, 1.5, 0), "steam", 0.8)
			f.game.notify_once("tune_wear_" + kind_of(b), "%s: на пределе здание изнашивается. Уменьшите «%s»." % [DB.building(b.type).get("name", b.type), str(kind(kind_of(b)).get("knob", "настройку"))], Color(1, 0.7, 0.3))


static func hinted() -> bool:
	var t := str(cfg().get("hint_tech", "t_tuning"))
	if t == "" or _game == null or _game.tech == null:
		return true
	return _game.tech.done.has(t) or not _game.tech.enabled()


## Текст для окна здания.
static func info(b) -> String:
	var id := kind_of(b)

	var q := quality(b)
	var rows := PackedStringArray()
	var effects: Dictionary = kind(id).get("effects", {})
	if b.beh == "generator":
		var base: float = float(b.p("power", 0)) * b.mult * Factory.clock(b)
		var gain := k(b, "supply")
		rows.append("%s [b]%.1f → %.1f[/b] (%+.1f%%) · %s %.1f" % [Lang.t("Мощность до"), base, base * gain, (gain-1)*100, Lang.t("Сейчас"), b.generated_power])
	elif b.beh in ["crafter","miner"]:
		rows.append("%s [b]%+.1f%%[/b]" % [Lang.t("Скорость цикла"), (k(b,"speed")-1)*100])
		if effects.has("output"):
			rows[-1] += " · %s %.1f%%" % [Lang.t("Шанс +1 за цикл"), extra_chance(b)*100]
		if _game != null:
			var f = _game.factory
			var rate: float = f.rate_max(b)
			rows.append(Lang.t("Расчётный выпуск в минуту") + ("  %.1f → %.1f" % [f.rate_max(b,"",false),rate] if rate > 0 else "  —"))
	elif b.beh == "turret":
		rows.append("%s %+.1f%%" % [Lang.t("Урон"), (k(b,"damage")-1)*100])
	if effects.has("fuel"):
		rows.append("%s [b]%+.1f%%[/b]" % [Lang.t("Срок службы стержня" if b.p("reactor",false) else "Время горения следующей порции"), (k(b,"fuel")-1)*100])
	var status := Lang.t("Вне зоны")
	if danger(b):
		status = "[color=#ff8844]" + Lang.t("Перегрев · износ") + "[/color]"
	elif too_low(b):
		status = "[color=#88aaff]" + Lang.t("Слишком низко") + "[/color]"
	elif q > 0.85:
		status = "[color=#ffd36a]" + Lang.t("Золотая зона!") + "[/color]"
	elif q > 0.0:
		status = "[color=#a0e080]" + Lang.t("Тепло… почти в зоне.") + "[/color]"
	if hinted():
		status += " · %s %.2f" % [Lang.t("Оптимум"),center(id)]
	else:
		status += " · " + Lang.t("Откройте «Тонкую настройку»")
	rows.append(status)
	return "\n".join(rows)
