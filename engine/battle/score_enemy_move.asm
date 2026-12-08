; Estimate the benefit of the loaded enemy move, in sixteenths of an HP.
; The caller sets hWhoseTurn and saves the battle damage and move variables.
AIScoreEnemyMove:
	xor a
	ld [wAICriticalChance], a
	ld a, [wEnemyMoveNum]
	cp COUNTER
	jp z, .noScore ; depends on the move the player uses this turn
	ld a, [wPlayerBattleStatus1]
	bit INVULNERABLE, a
	jr z, .checkEffect
	ld a, [wEnemyMoveEffect]
	cp SWIFT_EFFECT
	jr z, .checkEffect
	; Non-targeting status moves and charge turns can still be useful.
	ld a, [wEnemyMovePower]
	and a
	jr z, .checkEffect
	ld a, [wEnemyMoveEffect]
	cp CHARGE_EFFECT
	jr z, .checkEffect
	cp FLY_EFFECT
	jp nz, .noScore
.checkEffect
	ld a, [wEnemyMoveEffect]
	cp DREAM_EATER_EFFECT
	jr nz, .checkDamageEffect
	ld a, [wBattleMonStatus]
	and SLP_MASK
	jp z, .noScore
	ld a, DREAM_EATER_EFFECT
.checkDamageEffect
	cp SUPER_FANG_EFFECT
	jp z, .superFang
	cp SPECIAL_DAMAGE_EFFECT
	jp z, .fixedDamage
	cp OHKO_EFFECT
	jp z, .ohko
	ld a, [wEnemyMovePower]
	and a
	jp z, .statusMove

	call GetDamageVarsForEnemyAttack
	inc c
	dec c
	jp z, .noScore ; scaled defense can round down to zero
	call CalculateDamage
	call AdjustDamageForMoveType
	ld a, [wAIProbingReserve]
	and a
	jr nz, .reserveDamage
	ld a, [wEnemyMonBaseStats + STAT_SPEED - 1]
	srl a
	ld b, a
	ld hl, wEnemyMovePower
	ld de, wEnemyBattleStatus2
	call GetCriticalHitChance
	ld a, b
	ld [wAICriticalChance], a
.damageRoll
	ld hl, wDamage
	ld d, [hl]
	inc hl
	ld e, [hl]
	call .recordMaximum
	ld a, d
	or e
	jp z, .noScore

	; Average the damage roll (217 through 255 out of 255).
	ld a, 237
	call .multiply
	ldh a, [hProduct + 1]
	ld d, a
	ldh a, [hProduct + 2]
	ld e, a
	ld a, d
	or e
	jr nz, .countHits
	inc e ; 1 damage bypasses the random roll
	jr .countHits
.reserveDamage
	ld hl, wDamage
	ld d, [hl]
	inc hl
	ld e, [hl]
	ld a, d
	or e
	ret z
.countHits
	ld h, d
	ld l, e
	ld a, [wEnemyMoveEffect]
	cp ATTACK_TWICE_EFFECT
	jr z, .twoHits
	cp TWINEEDLE_EFFECT
	jr z, .twoHits
	cp TWO_TO_FIVE_ATTACKS_EFFECT
	jr nz, .damageValue
	add hl, de ; these moves hit three times on average
.twoHits
	add hl, de
	ld d, h
	ld e, l
	; Multi-hit count varies, so use its average for the KO estimate.
	call .recordMaximum
.damageValue
	; Cap overkill to the HP the move can actually remove.
	ld hl, wBattleMonHP
	ld b, [hl]
	inc hl
	ld c, [hl]
	ld a, [wPlayerBattleStatus2]
	bit HAS_SUBSTITUTE_UP, a
	jr z, .compareHP
	ld b, 0
	ld a, [wPlayerSubstituteHP]
	ld c, a
	inc bc ; the substitute breaks only when damage exceeds its HP
.compareHP
	push bc
	call .recordAttack
	pop bc
	ld a, [wAIProbingReserve]
	and a
	ret nz
	ld a, e
	sub c
	ld a, d
	sbc b
	jr c, .lessThanHP
	ld d, b
	ld e, c
	jr .adjustAttack
.lessThanHP
	ld a, [wEnemyMoveEffect]
	cp HYPER_BEAM_EFFECT
	jr z, .halveScore
.adjustAttack
	ld a, [wEnemyMoveEffect]
	cp EXPLODE_EFFECT
	jr z, .explosion
	cp CHARGE_EFFECT
	jr z, .halveScore
	cp FLY_EFFECT
	jr z, .halveScore
	callfar AIValueAttackOutcome
	jp .withAccuracy
.explosion
	ld a, [wEnemyBattleStatus2]
	bit USING_X_ACCURACY, a
	jr nz, .certainExplosion
	call CalcHitChance
	callfar AIValueSelfKO
	ld a, d
	or e
	ret z
	ld a, [wEnemyMoveAccuracy]
	jp .scaleAccuracy
.certainExplosion
	callfar AIValueSelfKO
	jp .certain
.halveScore
	srl d
	rr e
	jp .withAccuracy

.superFang
	ld hl, wBattleMonHP
	ld a, [hli]
	srl a
	ld d, a
	ld a, [hl]
	rra
	ld e, a
	ld a, d
	or e
	jr nz, .fixedValue
	inc e
	jr .fixedValue
.fixedDamage
	ld d, 0
	ld a, [wEnemyMonLevel]
	ld e, a
	ld a, [wEnemyMoveNum]
	cp SEISMIC_TOSS
	jr z, .fixedValue
	cp NIGHT_SHADE
	jr z, .fixedValue
	cp SONICBOOM
	jr z, .sonicBoom
	cp DRAGON_RAGE
	jr z, .dragonRage
	srl e ; Psywave averages about 3/4 of the user's level
	ld a, e
	srl a
	add e
	ld e, a
	jr .fixedValue
.sonicBoom
	ld e, SONICBOOM_DAMAGE
	jr .fixedValue
.dragonRage
	ld e, DRAGON_RAGE_DAMAGE
	jr .fixedValue
.ohko
	ld hl, wBattleMonSpeed
	ld de, wEnemyMonSpeed
	ld c, 2
	call StringCmp
	jp c, .noScore
	ld hl, wDamage
	xor a
	ld [hli], a
	ld [hl], 4 ; enough damage to distinguish a 1/4 resistance from an immunity
	call AdjustDamageForMoveType
	ld a, [wDamage + 1]
	and a
	jr z, .noScore
	ld hl, wBattleMonHP
	ld d, [hl]
	inc hl
	ld e, [hl]
.fixedValue
	call .recordMaximum
	jp .damageValue

.recordMaximum
	ld a, d
	ld [wAIRawProjectedDamage], a
	ld a, e
	ld [wAIRawProjectedDamage + 1], a
	ret

.statusMove
	callfar AIGetStatusMoveScore
	jr c, .certain
.withAccuracy
	ld a, d
	or e
	ret z
	ld a, [wEnemyMoveEffect]
	cp SWIFT_EFFECT
	jr z, .certain
	ld a, [wEnemyBattleStatus2]
	bit USING_X_ACCURACY, a
	jr nz, .certain
	push de
	call CalcHitChance
	pop de
	ld a, [wEnemyMoveAccuracy]
	cp 85 percent
	jr nc, .scaleAccuracy
	; An optimistic knockout with a very inaccurate move should not
	; prevent a trainer from healing or switching to stay in the fight.
	ld a, [wAIMoveScoreSlot]
	add a
	ld c, a
	ld b, 0
	ld hl, wAIMoveDamageValues
	add hl, bc
	xor a
	ld [hli], a
	ld [hl], a
	ld a, [wEnemyMoveAccuracy]
.scaleAccuracy
	call .multiply
	; Divide the product by 16 to retain fractional HP in the score.
	ldh a, [hProduct + 1]
	ld b, a
	ldh a, [hProduct + 2]
	ld d, a
	ldh a, [hProduct + 3]
	ld e, a
	ld c, 4
.shiftProduct
	srl b
	rr d
	rr e
	dec c
	jr nz, .shiftProduct
	inc de ; keep low-probability moves above moves that cannot work
	ret
.certain
	ld a, d
	or e
	ret z
	ld b, 4
.shiftScore
	sla e
	rl d
	dec b
	jr nz, .shiftScore
	inc de
	ret
.noScore
	ld de, 0
	ret
.multiply
	ldh [hMultiplier], a
	xor a
	ldh [hMultiplicand], a
	ld a, d
	ldh [hMultiplicand + 1], a
	ld a, e
	ldh [hMultiplicand + 2], a
	jp Multiply

; Save the strongest repeatable hit for the turn and setup evaluators.
.recordAttack
	ld a, [wEnemyMoveEffect]
	cp CHARGE_EFFECT
	ret z
	cp FLY_EFFECT
	ret z
	cp EXPLODE_EFFECT
	ret z
	cp OHKO_EFFECT
	ret z
	ld a, [wAIMoveScoreSlot]
	add a
	ld c, a
	ld b, 0
	ld hl, wAIMoveDamageValues
	add hl, bc
	ld [hl], d
	inc hl
	ld [hl], e
	ld hl, wAIBestAttackDamage
	ld a, d
	cp [hl]
	ret c
	jr nz, .store
	inc hl
	ld a, e
	cp [hl]
	ret c
	ret z
	dec hl
.store
	ld [hl], d
	inc hl
	ld [hl], e
	xor a
	ld [wAIBestAttackCategory], a
	ld a, [wEnemyMoveEffect]
	cp SPECIAL_DAMAGE_EFFECT
	ret z
	cp SUPER_FANG_EFFECT
	ret z
	push de
	call AIEnemyMoveCategory
	ld [wAIBestAttackCategory], a
	pop de
	ret

AIEnemyMoveCategory:
	ld hl, wEnemyMoveNum
AIBattleMoveCategory:
	ld a, [hli]
	ld c, a
	inc hl
	inc hl
	ld a, [hl]
	cp SPECIAL
	ld hl, PhysicalToSpecialMoves
	ld b, 1
	jr c, .loop
	ld hl, SpecialToPhysicalMoves
	ld b, 2
.loop
	ld a, [hli]
	cp c
	jr z, .opposite
	inc a
	jr nz, .loop
	ld a, b
	ret
.opposite
	ld a, 3
	sub b
	ret

; Estimate a loaded, revealed player attack or inferred STAB attack.
AIEstimatePlayerDamage:
	ld hl, wPlayerMoveNum
	call AIBattleMoveCategory
	ld [wAIThreatCategory], a
	ld a, [wPlayerMoveEffect]
	cp OHKO_EFFECT
	jr z, .none
	cp SUPER_FANG_EFFECT
	jr z, .half
	cp SPECIAL_DAMAGE_EFFECT
	jr z, .fixed
	call GetDamageVarsForPlayerAttack
	jr z, .none
	inc c
	dec c
	jr z, .none
	call CalculateDamage
	call AdjustDamageForMoveType
	ld hl, wDamage
	ld d, [hl]
	inc hl
	ld e, [hl]
	ld a, [wPlayerMoveEffect]
	cp ATTACK_TWICE_EFFECT
	jr z, .twoHits
	cp TWINEEDLE_EFFECT
	jr z, .twoHits
	cp TWO_TO_FIVE_ATTACKS_EFFECT
	ret nz
	sla e
	rl d
	ld hl, wDamage
	ld a, [hli]
	ld l, [hl]
	ld h, a
	add hl, de
	ld d, h
	ld e, l
	ret
.twoHits
	sla e
	rl d
	ret
.half
	ld hl, wEnemyMonHP
	ld d, [hl]
	inc hl
	ld e, [hl]
	srl d
	rr e
	ld a, d
	or e
	ret nz
	inc e
	ret
.fixed
	ld d, 0
	ld a, [wBattleMonLevel]
	ld e, a
	ld a, [wPlayerMoveNum]
	cp SEISMIC_TOSS
	ret z
	cp NIGHT_SHADE
	ret z
	ld e, SONICBOOM_DAMAGE
	cp SONICBOOM
	ret z
	ld e, DRAGON_RAGE_DAMAGE
	cp DRAGON_RAGE
	ret z
	ld a, [wBattleMonLevel]
	srl a
	ld e, a
	srl a
	add e
	ld e, a
	ret
.none
	ld de, 0
	ret
