-- 命与灾扩展 AI
-- 采用保守目标过滤和明确的资源阈值：毒、蛊、意志等限量资源优先用于
-- 能改变行动顺序、打断核心或完成击杀的场合。

local function myz_enemy(self, targets, sort_key)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    if sort_key then self:sort(list, sort_key) end
    for _, player in ipairs(list) do
        if self:isEnemy(player) then return player end
    end
    return list[1]
end

local function myz_friend(self, targets, sort_key)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    if sort_key then self:sort(list, sort_key) end
    for _, player in ipairs(list) do
        if self:isFriend(player) then return player end
    end
    return list[1]
end

-- 吉平：蛊优先投给回合临近且难回复的敌人；濒死保留至少一枚蛊。
sgs.ai_skill_invoke.luagudu = function(self, data)
    return self.player:getMark("@gu") > 0 and #self.enemies > 0
end
sgs.ai_skill_playerchosen.luagudu = function(self, targets)
    return myz_enemy(self, targets, "hp")
end
sgs.ai_skill_use["@@luagudu"] = function(self)
    local target = myz_enemy(self, self.room:getOtherPlayers(self.player), "hp")
    if target and self.player:getMark("@gu") > 0 then
        return "#luagudu_card:.:->" .. target:objectName()
    end
    return "."
end

-- 张仪：连横优先与敌方交换牌区，韬略只防御敌方伤害牌。
sgs.ai_skill_invoke.lianheng = true
sgs.ai_skill_playerchosen.lianheng = function(self, targets)
    return myz_enemy(self, targets, "handcard")
end
-- 韬略为常时AI：技能本体询问时未传递 CardEffect，
-- 且询问时机已限定为其他角色的锦囊或杀，因此直接发动。
sgs.ai_skill_invoke.taolue = true

-- 新黄月英：灵心通常发动；巧鉴把摸牌交给最缺牌的友方。
sgs.ai_skill_invoke.newjizhi = true
sgs.ai_skill_invoke.qiaojianmubiao = function(self)
    return self.player:getHandcardNum() < self.player:getHp() + 1
end
sgs.ai_skill_invoke.qiaojianmopai = true
sgs.ai_skill_playerchosen.qiaojianxuanren = function(self, targets)
    return myz_friend(self, targets, "handcard")
end

-- 新司马懿：反馈优先拿敌方装备或保命牌；鬼才优先用同类型低价值牌改判。
sgs.ai_skill_invoke.newfankui = true
sgs.ai_skill_playerchosen.newfankui = function(self, targets)
    return myz_enemy(self, targets, "defense")
end
sgs.ai_skill_cardask["@newguicai"] = function(self)
    local judge = self.player:getTag("Judge"):toJudge()
    if not judge then return "." end
    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    for _, card in ipairs(cards) do
        if card:getType() == judge.card:getType() then
            return card:getEffectiveId()
        end
    end
    if not judge:isGood() and #cards > 0 then
        return cards[1]:getEffectiveId()
    end
    return "."
end

-- 张星彩：甚贤可稳定收益；枪舞按距离和点数选择杀。
sgs.ai_skill_invoke.shenxian = true
sgs.ai_skill_invoke.qiangwu = true
sgs.ai_skill_cardask["qiangwutip"] = function(self)
    return self:getCardId("Slash") or "."
end

-- 张绣：雄乱只在伤害牌足以击杀且能处理干扰防具时发动。
-- 火攻不计入伤害牌；若有青釭剑或拆/顺，先按防具会被正确处理计算。
local function myz_zx_handcards(self)
    return sgs.QList2Table(self.player:getHandcards())
end

local function myz_zx_is_burst_card(card)
    return card:inherits("Slash")
        or card:inherits("Duel")
        or card:inherits("SavageAssault")
        or card:inherits("ArcheryAttack")
end

local function myz_zx_is_armor_remover(card)
    return card:inherits("Snatch") or card:inherits("Dismantlement")
end

local function myz_zx_active_target(self)
    if self.player:getMark("xiongluanused") <= 0 then return nil end
    for _, player in ipairs(sgs.QList2Table(self.room:getOtherPlayers(self.player))) do
        if player:isAlive() and player:getMark("@xiongluan") > 0 then
            return player
        end
    end
    return nil
end

local function myz_zx_held_qinggang(self)
    for _, card in ipairs(myz_zx_handcards(self)) do
        if card:inherits("QinggangSword") and not self.player:isJilei(card)
            and not self.player:isLocked(card) then
            return card
        end
    end
    return nil
end

local function myz_zx_find_armor_remover(self)
    for _, card in ipairs(myz_zx_handcards(self)) do
        if myz_zx_is_armor_remover(card) and not self.player:isJilei(card)
            and not self.player:isLocked(card) then
            return card
        end
    end
    return nil
end

local function myz_zx_slash_nature(self, card)
    if self.player:hasSkill("zonghuo") then return sgs.DamageStruct_Fire end
    if card:inherits("FireSlash") then return sgs.DamageStruct_Fire end
    if card:inherits("ThunderSlash") then return sgs.DamageStruct_Thunder end
    return sgs.DamageStruct_Normal
end

local function myz_zx_armor_blocks_slash(self, card, target)
    local armor = target:getArmor()
    if armor then
        if armor:inherits("RenwangShield") and card:isBlack() then
            return true
        elseif armor:inherits("Vine")
            and myz_zx_slash_nature(self, card) == sgs.DamageStruct_Normal then
            return true
        elseif armor:inherits("EightDiagram") then
            return true
        end
    elseif target:hasSkill("bazhen") then
        -- 八阵在没有实体防具时仍视为装备八卦阵，且不能被拆/顺移除。
        return true
    end
    return false
end

local function myz_zx_armor_blocks_aoe(target, card)
    local armor = target:getArmor()
    if not armor then return false end
    -- 青釭剑只对杀生效；南蛮、万箭仍会被藤甲或护心镜挡下。
    return (armor:inherits("Vine") and card:inherits("AOE"))
        or (armor:inherits("Hxj") and card:inherits("AOE"))
end

local function myz_zx_armor_blocks_card(self, card, target, qinggang_ready)
    if card:inherits("Slash") then
        if qinggang_ready then return false end
        return myz_zx_armor_blocks_slash(self, card, target)
    elseif card:inherits("AOE") then
        return myz_zx_armor_blocks_aoe(target, card)
    end
    return false
end

local function myz_zx_armor_blocks_any_burst(self, target, qinggang_ready)
    for _, card in ipairs(myz_zx_handcards(self)) do
        if not self.player:isJilei(card) and not self.player:isLocked(card)
            and myz_zx_is_burst_card(card)
            and myz_zx_armor_blocks_card(self, card, target, qinggang_ready) then
            return true
        end
    end
    return false
end

local function myz_zx_armor_blocks_any_slash(self, target)
    for _, card in ipairs(myz_zx_handcards(self)) do
        if not self.player:isJilei(card) and not self.player:isLocked(card)
            and card:inherits("Slash")
            and myz_zx_armor_blocks_slash(self, card, target) then
            return true
        end
    end
    return false
end

local function myz_zx_removal_plan(self, target)
    local qinggang_ready = self.player:hasWeapon("qinggang_sword")
        or myz_zx_held_qinggang(self) ~= nil
    local blocked = myz_zx_armor_blocks_any_burst(self, target, qinggang_ready)
    if not blocked then return false, true end

    -- 实体防具可由拆/顺处理；没有实体防具的“八阵”只能靠青釭剑处理。
    if target:getArmor() == nil or myz_zx_find_armor_remover(self) == nil then
        return false, false
    end
    return true, true
end

local function myz_zx_slash_base_effective(self, card, target, armor_present)
    if self.room:isProhibited(self.player, target, card) then return false end
    if target:hasSkill("zuixiang") and target:isLocked(card) then return false end
    if target:hasSkill("zhichi") and target:hasFlag("Zhichi") then return false end
    if not armor_present and target:hasSkill("yizhong") and not card:isRed() then
        return false
    end
    if not armor_present and target:hasSkill("luatengbing")
        and myz_zx_slash_nature(self, card) == sgs.DamageStruct_Normal then
        return false
    end
    return self:damageIsEffective(target, myz_zx_slash_nature(self, card))
end

local function myz_zx_aoe_base_effective(self, card, target, armor_present)
    if self.room:isProhibited(self.player, target, card) then return false end
    if target:isLocked(card) then return false end
    if self:hasSkills("wuyan|noswuyan") then return false end
    if card:inherits("SavageAssault")
        and (target:hasSkill("huoshou") or target:hasSkill("juxiang")) then
        return false
    end
    if target:hasSkill("zhichi") and target:hasFlag("Zhichi") then return false end
    if target:hasSkill("danlao") and self.room:getAlivePlayers():length() > 2 then
        return false
    end
    if target:getMark("@fog") > 0 then return false end
    if armor_present and myz_zx_armor_blocks_aoe(target, card) then return false end
    return true
end

local function myz_zx_burst_effective(self, card, target, armor_removed, qinggang_ready)
    if self.player:isJilei(card) or self.player:isLocked(card) then return false end
    local armor_present = target:getArmor() ~= nil and not armor_removed
    if card:inherits("Slash") then
        if not myz_zx_slash_base_effective(self, card, target, armor_present) then
            return false
        end
        if armor_removed or qinggang_ready then return true end
        return not myz_zx_armor_blocks_slash(self, card, target)
    elseif card:inherits("Duel") then
        -- 雄乱目标不能打出手牌，因此其手牌中的杀不能响应决斗。
        return self:hasTrickEffective(card, target)
    elseif card:inherits("AOE") then
        return myz_zx_aoe_base_effective(self, card, target, armor_present)
    end
    return false
end

local function myz_zx_can_burst(self, target)
    if target == nil or target:isDead() or not self:isEnemy(target) then
        return false
    end
    local armor_removed, possible = myz_zx_removal_plan(self, target)
    if not possible then return false end

    local qinggang_ready = self.player:hasWeapon("qinggang_sword")
        or myz_zx_held_qinggang(self) ~= nil
    local count = 0
    for _, card in ipairs(myz_zx_handcards(self)) do
        if myz_zx_is_burst_card(card)
            and myz_zx_burst_effective(self, card, target, armor_removed, qinggang_ready) then
            count = count + 1
        end
    end
    return count > 0 and target:getHp() <= count + 1
end

local function myz_zx_choose_target(self, targets)
    local candidates = {}
    for _, target in ipairs(sgs.QList2Table(targets)) do
        if myz_zx_can_burst(self, target) then
            table.insert(candidates, target)
        end
    end
    if #candidates == 0 then return nil end
    -- 满足斩杀条件后优先选择威胁最高的目标，而不是随机选人。
    self:sort(candidates, "threat")
    return candidates[1]
end

local function myz_zx_should_equip_qinggang(self, target, card)
    return target ~= nil and card ~= nil and card:inherits("QinggangSword")
        and myz_zx_armor_blocks_any_slash(self, target)
end

local function myz_zx_should_remove_armor(self, target)
    local armor_removed = myz_zx_removal_plan(self, target)
    return armor_removed
end

local function myz_zx_should_drink(self)
    local target = myz_zx_active_target(self)
    if target == nil or self.player:hasUsed("Analeptic")
        or self.player:hasFlag("drank") then
        return false
    end

    local armor_removed, possible = myz_zx_removal_plan(self, target)
    if not possible then return false end
    local qinggang_ready = self.player:hasWeapon("qinggang_sword")
        or myz_zx_held_qinggang(self) ~= nil
    local has_analeptic, has_slash = false, false
    for _, card in ipairs(myz_zx_handcards(self)) do
        if card:inherits("Analeptic") and card:isAvailable(self.player) then
            has_analeptic = true
        elseif card:inherits("Slash")
            and myz_zx_burst_effective(self, card, target, armor_removed, qinggang_ready) then
            has_slash = true
        end
    end
    return has_analeptic and has_slash
end

sgs.ai_skill_invoke.xiongluan = function(self)
    local target = myz_zx_choose_target(self, self.room:getOtherPlayers(self.player))
    self.myz_zx_planned_target = target
    return target ~= nil
end
sgs.ai_skill_playerchosen.xuanzedaomeidan = function(self, targets)
    local planned = self.myz_zx_planned_target
    self.myz_zx_planned_target = nil
    if planned and myz_zx_can_burst(self, planned) then return planned end
    return myz_zx_choose_target(self, targets)
end
sgs.ai_skill_invoke.congjian = true
sgs.ai_skill_playerchosen.congjian = function(self, targets)
    return myz_friend(self, targets, "handcard")
end

-- 牛辅：五箭逐项设置资源门槛。
sgs.ai_skill_cardask["@wujianone-discard"] = function(self)
    return self:getCardId("Slash") or "."
end
sgs.ai_skill_invoke["@wujiantwo"] = function(self)
    return self.player:getHp() > 1
end
sgs.ai_skill_cardask["@wujianthree-discard"] = function(self)
    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    for _, card in ipairs(cards) do
        if card:inherits("TrickCard") and card:isBlack() then
            return card:getEffectiveId()
        end
    end
    return "."
end
sgs.ai_skill_cardask["@wujianfour-discard"] = function(self)
    if self.player:getHp() <= 2 then return "." end
    local cards = sgs.QList2Table(self.player:getHandcards())
    self:sortByUseValue(cards, true)
    for _, card in ipairs(cards) do
        if card:inherits("TrickCard") and card:isRed() then
            return card:getEffectiveId()
        end
    end
    return "."
end
sgs.ai_skill_cardask["@wujianfive-discard"] = function(self)
    local cards = sgs.QList2Table(self.player:getCards("he"))
    self:sortByUseValue(cards, true)
    for _, card in ipairs(cards) do
        if card:inherits("EquipCard") then
            return card:getEffectiveId()
        end
    end
    return "."
end

-- 麹义：保持手牌最多并优先近距离目标。
sgs.ai_skill_invoke.fuqi = true
sgs.ai_cardneed.dinglue = function(to, card)
    return to:getHandcardNum() < to:getHp() + 1 and card:getTypeId() ~= sgs.Card_Equip
end

-- 狄青：定略只替换真正低价值的已摸牌。
-- 原本已有闪时，新摸到的闪可替换；酒和无懈可击视为低价值。
local function myz_has_original_jink(self)
    for _, card in sgs.qlist(self.player:getHandcards()) do
        if card:inherits("Jink")
            and not self.player:hasFlag("dinglueCard:" .. card:getId()) then
            return true
        end
    end
    return false
end

local function myz_dinglue_is_replaceable(self, card)
    if card:inherits("Analeptic") or card:inherits("Nullification") then
        return true
    end
    if card:inherits("Jink") then
        return myz_has_original_jink(self)
    end
    if card:inherits("Peach") or card:inherits("ExNihilo") then
        return false
    end
    if self:getKeepValue(card, {}) >= 3 then return false end
    if self:getUseValue(card) >= 5 then return false end
    return true
end

sgs.ai_skill_invoke.dinglue = function(self)
    for _, card in sgs.qlist(self.player:getHandcards()) do
        if self.player:hasFlag("dinglueCard:" .. card:getId())
            and myz_dinglue_is_replaceable(self, card) then
            return true
        end
    end
    return false
end
sgs.ai_skill_playerchosen.dinglue = function(self, targets)
    return myz_enemy(self, targets, "defense")
end
sgs.ai_skill_use["@dinglue"] = function(self)
    local marked = {}
    for _, card in sgs.qlist(self.player:getHandcards()) do
        if self.player:hasFlag("dinglueCard:" .. card:getId())
            and myz_dinglue_is_replaceable(self, card) then
            table.insert(marked, card)
        end
    end
    if #marked == 0 then return "." end
    self:sortByKeepValue(marked, false, {})
    local ids = {}
    for _, card in ipairs(marked) do
        table.insert(ids, card:getEffectiveId())
        if #ids >= 2 then break end
    end
    return "#dinglue:" .. table.concat(ids, "+") .. ":->."
end

-- 狄青：骁勇会让普通梅花杀、南蛮和万箭的伤害减为0，因此不响应。
-- 梅花决斗仍走普通的响应逻辑；酒杀伤害即使减1后仍会受伤，仍应响应。
local function myz_xiaoyong_ignores_club_aoe(self, data)
    if not self.player:hasSkill("xiaoyong") or not data then return false end
    local effect = data:toCardEffect()
    return effect and effect.card and effect.card:getSuit() == sgs.Card_Club
end

local myz_original_savage_cardask = sgs.ai_skill_cardask["savage-assault-slash"]
sgs.ai_skill_cardask["savage-assault-slash"] = function(self, data, pattern, target)
    if myz_xiaoyong_ignores_club_aoe(self, data) then return "." end
    return myz_original_savage_cardask(self, data, pattern, target)
end

local myz_original_archery_cardask = sgs.ai_skill_cardask["archery-attack-jink"]
sgs.ai_skill_cardask["archery-attack-jink"] = function(self, data, pattern, target)
    if myz_xiaoyong_ignores_club_aoe(self, data) then return "." end
    return myz_original_archery_cardask(self, data, pattern, target)
end

local myz_original_slash_jink = sgs.ai_skill_cardask["slash-jink"]
sgs.ai_skill_cardask["slash-jink"] = function(self, data, pattern, target)
    if self.player:hasSkill("xiaoyong") and data then
        local effect = data:toSlashEffect()
        local slash = effect and effect.slash
        if slash and slash:getSuit() == sgs.Card_Club
            and not slash:hasFlag("drank") then
            return "."
        end
    end
    return myz_original_slash_jink(self, data, pattern, target)
end

-- 刘谌：先用其他可用牌，剩余手牌作为最后的战绝【决斗】打出。
local zhanjue_skill = {}
zhanjue_skill.name = "zhanjuevs"
table.insert(sgs.ai_skills, zhanjue_skill)
zhanjue_skill.getTurnUseCard = function(self)
    if self.myz_suppress_zhanjue then return nil end
    if self.player:getMark("zhanjuewin") >= 2 or self.player:isKongcheng() then return nil end
    local subcards = {}
    for _, card in sgs.qlist(self.player:getHandcards()) do
        table.insert(subcards, card:getEffectiveId())
    end
    if #subcards == 0 then return nil end
    return sgs.Card_Parse(
        "duel:zhanjuevs[no_suit:0]=" .. table.concat(subcards, "+")
    )
end

-- 先按原逻辑规划不含战绝的出牌；只要还有可正常使用的牌，就本轮不发动战绝。
-- 其他牌处理完后重新规划，才允许把当时剩余的全部手牌作为战绝【决斗】。
local myz_original_get_turn_use = SmartAI.getTurnUse
function SmartAI:getTurnUse()
    if self.player:hasSkill("zhanjuevs") then
        self.myz_suppress_zhanjue = true
        local normal_turn_use = myz_original_get_turn_use(self)
        self.myz_suppress_zhanjue = nil
        if #normal_turn_use > 0 then return normal_turn_use end
    end
    return myz_original_get_turn_use(self)
end

-- 雄乱发动后的专用出牌流程。
-- 没有青釭剑且防具有效时先拆/顺；有酒时先喝酒；杀优先于其他伤害牌，
-- 所有伤害牌均排在普通牌和酒之后。
local myz_original_use_equip_card = SmartAI.useEquipCard
function SmartAI:useEquipCard(card, use)
    local target = myz_zx_active_target(self)
    if target and myz_zx_should_equip_qinggang(self, target, card) then
        use.card = card
        return
    end
    return myz_original_use_equip_card(self, card, use)
end

local function myz_zx_try_force_armor_removal(self, card, use)
    local target = myz_zx_active_target(self)
    if target and myz_zx_is_armor_remover(card)
        and myz_zx_should_remove_armor(self, target) then
        local armor = target:getArmor()
        if armor and self:hasTrickEffective(card, target) then
            use.card = card
            if use.to then
                use.to:append(target)
                sgs.ai_skill_cardchosen[card:objectName()] = armor:getEffectiveId()
            end
            return true
        end
    end
    return false
end

local myz_original_use_snatch = SmartAI.useCardSnatch
function SmartAI:useCardSnatch(card, use)
    if myz_zx_try_force_armor_removal(self, card, use) then return end
    return myz_original_use_snatch(self, card, use)
end

local myz_original_use_dismantlement = SmartAI.useCardDismantlement
function SmartAI:useCardDismantlement(card, use)
    if myz_zx_try_force_armor_removal(self, card, use) then return end
    return myz_original_use_dismantlement(self, card, use)
end

local function myz_zx_planned_card_effective(self, card, target)
    local armor_removed, possible = myz_zx_removal_plan(self, target)
    if not possible then return false end
    local qinggang_ready = self.player:hasWeapon("qinggang_sword")
        or myz_zx_held_qinggang(self) ~= nil
    return myz_zx_burst_effective(self, card, target, armor_removed, qinggang_ready)
end

local myz_original_use_card_slash = SmartAI.useCardSlash
function SmartAI:useCardSlash(card, use)
    local target = myz_zx_active_target(self)
    if target then
        if not self:slashIsAvailable() or not self.player:canSlash(target, true) then
            return
        end
        local effective
        if use.isDummy then
            effective = myz_zx_planned_card_effective(self, card, target)
        else
            effective = myz_zx_burst_effective(
                self, card, target, false, self.player:hasWeapon("qinggang_sword")
            )
        end
        if effective then
            use.card = card
            if use.to then use.to:append(target) end
        end
        return
    end
    return myz_original_use_card_slash(self, card, use)
end

local myz_original_use_card_duel = SmartAI.useCardDuel
function SmartAI:useCardDuel(card, use)
    local target = myz_zx_active_target(self)
    if target then
        if self:hasTrickEffective(card, target) then
            use.card = card
            if use.to then use.to:append(target) end
        end
        return
    end
    return myz_original_use_card_duel(self, card, use)
end

local myz_original_use_trick_card = SmartAI.useTrickCard
function SmartAI:useTrickCard(card, use)
    local target = myz_zx_active_target(self)
    if target and card:inherits("AOE") then
        -- 用户明确要求以击杀雄乱目标为先，群体伤害即使波及友方也必须使用。
        local effective
        if use.isDummy then
            effective = myz_zx_planned_card_effective(self, card, target)
        else
            effective = myz_zx_burst_effective(self, card, target, false, false)
        end
        if effective then use.card = card end
        return
    end
    return myz_original_use_trick_card(self, card, use)
end

local myz_original_use_basic_card = SmartAI.useBasicCard
function SmartAI:useBasicCard(card, use)
    if card:inherits("Analeptic") and card:isAvailable(self.player)
        and myz_zx_should_drink(self) then
        use.card = card
        return
    end
    return myz_original_use_basic_card(self, card, use)
end

-- 枪王在杀造成伤害后立即询问追加的杀；中途没有机会再喝酒，
-- 此处只选择当前能实际命中的杀，全部有效杀耗尽后停止。
sgs.ai_skill_cardask["@#qiangwang"] = function(self)
    local target = myz_zx_active_target(self)
    if target == nil then return "." end
    local slashes = {}
    for _, card in ipairs(myz_zx_handcards(self)) do
        if card:inherits("Slash") and not self.player:isLocked(card)
            and myz_zx_burst_effective(
                self, card, target, false, self.player:hasWeapon("qinggang_sword")
            ) then
            table.insert(slashes, card)
        end
    end
    if #slashes == 0 then return "." end
    self:sortByUseValue(slashes, true)
    return slashes[1]:getEffectiveId()
end

local myz_get_turn_use_with_zhanjue = SmartAI.getTurnUse
function SmartAI:getTurnUse()
    local turn_use = myz_get_turn_use_with_zhanjue(self)
    local target = myz_zx_active_target(self)
    if target == nil then return turn_use end

    local seen = {}
    for _, card in ipairs(turn_use) do
        seen[card:getEffectiveId()] = true
    end
    local function add_card(card)
        local card_id = card:getEffectiveId()
        if not seen[card_id] then
            seen[card_id] = true
            table.insert(turn_use, card)
        end
    end

    local held_qinggang = myz_zx_held_qinggang(self)
    if held_qinggang and myz_zx_should_equip_qinggang(self, target, held_qinggang) then
        add_card(held_qinggang)
    end

    if myz_zx_should_remove_armor(self, target) then
        for _, card in ipairs(myz_zx_handcards(self)) do
            if myz_zx_is_armor_remover(card) then add_card(card) end
        end
    end

    if myz_zx_should_drink(self) then
        for _, card in ipairs(myz_zx_handcards(self)) do
            if card:inherits("Analeptic") and card:isAvailable(self.player) then
                add_card(card)
                break
            end
        end
    end

    local has_slash = false
    for _, card in ipairs(turn_use) do
        if card:inherits("Slash") then has_slash = true break end
    end
    if not has_slash and self:slashIsAvailable() then
        local candidates = {}
        for _, card in ipairs(myz_zx_handcards(self)) do
            if card:inherits("Slash")
                and myz_zx_planned_card_effective(self, card, target) then
                table.insert(candidates, card)
            end
        end
        self:sortByUseValue(candidates, true)
        if #candidates > 0 then add_card(candidates[1]) end
    end

    for _, card in ipairs(myz_zx_handcards(self)) do
        if (card:inherits("Duel") or card:inherits("AOE"))
            and myz_zx_planned_card_effective(self, card, target) then
            add_card(card)
        end
    end
    return turn_use
end

local myz_original_dynamic_use_priority = SmartAI.getDynamicUsePriority
local myz_original_sort_by_dynamic_use_priority = SmartAI.sortByDynamicUsePriority
function SmartAI:sortByDynamicUsePriority(cards)
    local target = myz_zx_active_target(self)
    if target == nil then
        return myz_original_sort_by_dynamic_use_priority(self, cards)
    end

    local held_qinggang = myz_zx_held_qinggang(self)
    local should_remove = myz_zx_should_remove_armor(self, target)
    local should_drink = myz_zx_should_drink(self)
    local function priority(card)
        local original = myz_original_dynamic_use_priority(self, card) or 0
        if held_qinggang and card:getEffectiveId() == held_qinggang:getEffectiveId()
            and myz_zx_should_equip_qinggang(self, target, card) then
            return 300
        elseif should_remove and myz_zx_is_armor_remover(card) then
            return 290
        elseif card:inherits("Analeptic") and should_drink then
            return 90
        elseif card:inherits("Slash") then
            return 22
        elseif card:inherits("Duel") then
            return 21
        elseif card:inherits("AOE") then
            return 20
        end
        return 100 + math.max(original, 0)
    end

    table.sort(cards, function(a, b)
        local va, vb = priority(a), priority(b)
        if va ~= vb then return va > vb end
        return a:getNumber() > b:getNumber()
    end)
end

-- 武将策略索引：
-- 吉平：蛊优先投放给回合临近和难回复的敌人，濒死保留自救资源。
-- 张仪：连横交换区域牌，韬略只对敌方攻击判定。
-- 新黄月英：灵心稳定摸牌，巧鉴把额外摸牌交给缺牌友方。
-- 新司马懿：反馈拿敌方装备或保命牌，鬼才只在关键判定使用。
-- 张星彩：枪舞按点数、距离和目标数选择杀。
-- 张绣：雄乱按有效伤害牌和防具处理条件斩杀目标，发动后先拆防具、喝酒、集中追击。
-- 牛辅：五箭按击杀、装备和群体收益逐项设置资源门槛。
-- 麹义：保持最高手牌以触发骄恣，优先近距离目标。
-- 狄青：保留梅花伤害牌，定略换掉低效用牌。
-- 刘谌：优先使用其他可用手牌，最后再将剩余手牌当决斗发动战绝。
