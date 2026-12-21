-- 丁丁包扩展 AI
-- 统一原则：先过滤非法目标，再优先敌方核心、低防御或低体力目标；
-- 可选项只在收益明确时发动，限定技避免无谓自损。

local function jj_enemy(self, targets, sort_key)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    if sort_key then self:sort(list, sort_key) end
    for _, player in ipairs(list) do
        if self:isEnemy(player) then return player end
    end
    return list[1]
end

local function jj_friend(self, targets, sort_key)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end
    if sort_key then self:sort(list, sort_key) end
    for _, player in ipairs(list) do
        if self:isFriend(player) then return player end
    end
    return list[1]
end

-- 神黄盖：绝地只覆盖敌方关键牌，且确保三体力流失后仍可行动。
local juedi_skill = {}
juedi_skill.name = "juedi"
table.insert(sgs.ai_skills, juedi_skill)
juedi_skill.getTurnUseCard = function(self)
    if self.player:getMark("@juedi") <= 0 then return nil end
    if self.player:getHp() <= 3
        and self:getAllPeachNum() < (4 - self.player:getHp()) then
        return nil
    end
    return sgs.Card_Parse("#LuajuediCard:.:")
end

sgs.ai_skill_use_func["#LuajuediCard"] = function(card, use, self)
    local targets = sgs.QList2Table(self.room:getOtherPlayers(self.player))
    self:sort(targets, "defense")
    local chosen = {}
    for _, target in ipairs(targets) do
        if self:isEnemy(target) and not target:isNude() then
            table.insert(chosen, target)
            if #chosen >= 3 then break end
        end
    end
    if #chosen == 0 then return end
    use.card = card
    if use.to then
        for _, target in ipairs(chosen) do use.to:append(target) end
    end
end

-- 帕拉丁：红色伤害牌价值略高，无独立发动回调。
sgs.ai_use_value.FireSlash = math.max(sgs.ai_use_value.FireSlash or 0, 6.1)

-- 新郭嘉：自己成为目标时无条件发动；保护其他友方时须高于1血且持有闪或桃。
sgs.ai_skill_invoke.qizuo = function(self, data)
    if not data then return false end
    local effect = data:toCardEffect()
    if not effect or not effect.to then return false end
    -- 自己本来就是目标时，奇佐只增加判定和摸牌收益，不存在替他人承伤的风险。
    if effect.to:objectName() == self.player:objectName() then return true end
    if not effect.from or not self:isFriend(effect.to)
        or not self:isEnemy(effect.from) then
        return false
    end
    -- 为其他友方改目标前，先排除自身1血时无法承受伤害的情况。
    if self.player:getHp() <= 1 then return false end
    -- 自身高于1血时，仅在手中确有【闪】或【桃】可以应对后续伤害时发动。
    for _, card in sgs.qlist(self.player:getHandcards()) do
        if card:inherits("Jink") or card:inherits("Peach") then return true end
    end
    return false
end

-- 司马昭：谋略拿判定牌后，若下名摸牌者是敌方则压一张最差牌，
-- 否则弃掉最差牌；篡心优先换取治疗或偷取不会因回血获益的敌方手牌。
sgs.ai_skill_invoke.moulue = true
sgs.ai_skill_choice.moulue = function(self, choices)
    local current = self.room:getCurrent()
    if current then
        local drawer = current
        local phase = current:getPhase()
        if phase ~= sgs.Player_NotActive and phase > sgs.Player_Judge then
            drawer = current:getNextAlive()
        end
        if drawer and self:isEnemy(drawer) then
            return "fangpaidui"
        end
    end
    return "rengdiao"
end

local function jj_cuanxin_choice(self)
    local choice = self.cuanxin_choice
    self.cuanxin_choice = nil
    return choice
end
sgs.ai_skill_choice.cuanxincard = jj_cuanxin_choice
sgs.ai_skill_choice.cuanxin = jj_cuanxin_choice

-- 孔融：礼让优先帮助缺牌友方，名士优先保护自己和高危友方。
local function jj_best_viewed_card(self, card_ids)
    local cards = {}
    for _, card_id in ipairs(card_ids) do
        table.insert(cards, sgs.Sanguosha:getCard(card_id))
    end
    self:sortByUseValue(cards)
    return cards[1] and cards[1]:getEffectiveId() or -1
end

sgs.ai_skill_invoke.Lualirang = function(self)
    for _, player in sgs.qlist(self.room:getOtherPlayers(self.player)) do
        if not player:isKongcheng() and self:isFriend(player) then
            return true
        end
    end
    for _, player in sgs.qlist(self.room:getOtherPlayers(self.player)) do
        if player:getHandcardNum() >= 4 and self:isEnemy(player) then
            return true
        end
    end
    return false
end
sgs.ai_skill_playerchosen.Lualirang = function(self, targets)
    local list = sgs.QList2Table(targets)
    if #list == 0 then return nil end

    self:sort(list, "handcard")
    for _, player in ipairs(list) do
        if not player:isKongcheng() and self:isFriend(player) then
            return player
        end
    end

    self:sort(list, "handcard2")
    for _, player in ipairs(list) do
        if not player:isKongcheng() and self:isEnemy(player) then
            return player
        end
    end
    return nil
end
sgs.ai_skill_askforag.Lualirang = jj_best_viewed_card

sgs.ai_skill_invoke.Luamingshi = true
sgs.ai_skill_use["@@Luamingshi"] = function(self, prompt)
    local limit = self.player:getLostHp() + 1
    local candidates = sgs.QList2Table(self.room:getAlivePlayers())
    self:sort(candidates, "hp")

    local target_names = {}
    for _, candidate in ipairs(candidates) do
        if #target_names >= limit then break end
        if candidate:objectName() == self.player:objectName()
            or self:isFriend(candidate) then
            table.insert(target_names, candidate:objectName())
        end
    end

    if #target_names == 0 then return "." end
    return "#Luamingshi_card:.:->" .. table.concat(target_names, "+")
end

-- 曹氏：资赋仅在手牌全黑且能承受展示时发动。
sgs.ai_skill_invoke.zifu = function(self)
    if self.player:isKongcheng() then return false end
    for _, card in sgs.qlist(self.player:getHandcards()) do
        if card:isRed() then return false end
    end
    return true
end

-- 王元姬：洞悉保护友方；谦谨优先补最缺牌友方。
sgs.ai_skill_invoke.dongxi = function(self, data)
    if not data then return false end
    local effect = data:toCardEffect()
    return effect and effect.to and effect.from
        and self:isFriend(effect.to)
        and self:isEnemy(effect.from)
end
sgs.ai_skill_invoke.qianjin = function(self)
    return self.player:getHandcardNum() <= 1
end
sgs.ai_skill_playerchosen.qianjin = function(self, targets)
    return jj_friend(self, targets, "handcard")
end

-- 吕玲绮：惜弓、疾驰由锁定技自动结算；麒麟弓保留度提高。
local old_kylin_bow_value = sgs.ai_weapon_value.kylin_bow
sgs.ai_weapon_value.kylin_bow = function(self, enemy)
    if self.player:hasSkill("xigong") then
        return enemy and 4 or 12
    end
    return old_kylin_bow_value and old_kylin_bow_value(self, enemy) or 0
end

-- 天启者：圣矛选高威胁敌人；复苏救可立即行动的友方；限定技给核心友方额外回合。
sgs.ai_skill_invoke.shengmao = function(self)
    return #self.enemies > 0 and not self.player:isKongcheng()
end
sgs.ai_skill_playerchosen.shengmao = function(self, targets)
    return jj_enemy(self, targets, "defense")
end
sgs.ai_skill_invoke.chanhui = function(self)
    return self.player:getHandcardNum() > self.player:getHp()
end
sgs.ai_skill_invoke.fusu = function(self, data)
    if not data then return false end
    local dying = data:toDying()
    return dying and dying.who and self:isFriend(dying.who)
        and self.player:getHp() > 1
end
sgs.ai_skill_playerchosen.tianqishengguang = function(self, targets)
    return jj_friend(self, targets, "handcard")
end

-- 复仇者：限定技只打击敌方核心；普通伤害选择可迅速击倒的敌人。
sgs.ai_skill_invoke.emojingu = function(self)
    for _, enemy in ipairs(self.enemies) do
        if enemy:isWounded() or enemy:getHandcardNum() >= enemy:getHp() + 2 then
            return self.player:getHp() > 1
        end
    end
    return false
end
sgs.ai_skill_playerchosen.emojingu = function(self, targets)
    return jj_enemy(self, targets, "hp")
end

-- 补齐丁丁包中遗漏的主动视图技和 askForUseCard 分支。
local cuanxin_skill = {name = "cuanxin"}
table.insert(sgs.ai_skills, cuanxin_skill)
local function jj_cuanxin_plan(self)
    if self.player:isKongcheng() then return nil end

    local others = sgs.QList2Table(self.room:getOtherPlayers(self.player))
    if #others == 0 then return nil end

    if self.player:isWounded() then
        self:sort(others, "handcard")
        for _, target in ipairs(others) do
            if not target:isKongcheng() and self:isFriend(target) then
                return target, "tana"
            end
        end

        if self.player:getHp() <= 2 then
            for _, target in ipairs(others) do
                if self:isEnemy(target) and not target:isKongcheng()
                    and not target:isWounded() then
                    return target, "tana"
                end
            end
        end
    end

    local candidates = {}
    for _, target in ipairs(others) do
        if self:isEnemy(target) and not target:isKongcheng() then
            if not target:isWounded()
                or (target:getHp() >= 3 and target:getHandcardNum() >= 3) then
                table.insert(candidates, target)
            end
        end
    end
    if #candidates > 0 then
        self:sort(candidates, "handcard2")
        return candidates[1], "wona"
    end
end

cuanxin_skill.getTurnUseCard = function(self)
    if self.player:hasUsed("#cuanxincard") or self.player:isKongcheng() then return nil end
    local target, choice = jj_cuanxin_plan(self)
    if not target then return nil end
    self.cuanxin_choice = choice
    return sgs.Card_Parse("#cuanxincard:.:")
end
sgs.ai_skill_use_func["#cuanxincard"] = function(card, use, self)
    local target, choice = jj_cuanxin_plan(self)
    if not target then return end
    self.cuanxin_choice = choice
    use.card = card
    use.card:setSkillName("cuanxin")
    if use.to then use.to:append(target) end
end

local shengmao_skill = {name = "shengmao"}
table.insert(sgs.ai_skills, shengmao_skill)
shengmao_skill.getTurnUseCard = function(self)
    if self.player:hasFlag("shengmaoflag") or #self.enemies == 0 then return nil end
    for _, enemy in ipairs(self.enemies) do
        if self.player:inMyAttackRange(enemy) then
            return sgs.Card_Parse("#shengmaocard:.:")
        end
    end
end
sgs.ai_skill_use_func["#shengmaocard"] = function(card, use, self)
    local targets = {}
    for _, enemy in ipairs(self.enemies) do
        if self.player:inMyAttackRange(enemy) then table.insert(targets, enemy) end
    end
    if #targets == 0 then return end
    self:sort(targets, "hp")
    use.card = card
    if use.to then use.to:append(targets[1]) end
end

local tianqishengguang_skill = {name = "tianqishengguang"}
table.insert(sgs.ai_skills, tianqishengguang_skill)
tianqishengguang_skill.getTurnUseCard = function(self)
    if self.player:getMark("@tianqishengguang") <= 0 then return nil end
    local target = jj_friend(self, self.room:getOtherPlayers(self.player), "handcard")
    if not target then return nil end
    return sgs.Card_Parse("#tianqishengguang:.:")
end
sgs.ai_skill_use_func["#tianqishengguang"] = function(card, use, self)
    local target = jj_friend(self, self.room:getOtherPlayers(self.player), "handcard")
    if not target then return end
    use.card = card
    if use.to then use.to:append(target) end
end

local emojingu_skill = {name = "emojingu"}
table.insert(sgs.ai_skills, emojingu_skill)
emojingu_skill.getTurnUseCard = function(self)
    if self.player:getMark("@emojingu") <= 0 or #self.enemies == 0 then return nil end
    return sgs.Card_Parse("#emojingu:.:")
end
sgs.ai_skill_use_func["#emojingu"] = function(card, use, self)
    local target = jj_enemy(self, self.room:getOtherPlayers(self.player), "hp")
    if not target then return end
    use.card = card
    if use.to then use.to:append(target) end
end

sgs.ai_skill_use["@@moulue"] = function(self)
    local cards = sgs.QList2Table(self.player:getHandcards())
    if #cards == 0 then return "." end
    self:sortByUseValue(cards, true)
    for _, candidate in ipairs(cards) do
        if not candidate:isEquipped() then
            return "#mouluecard:" .. candidate:getEffectiveId() .. ":->."
        end
    end
    return "."
end

sgs.ai_skill_use["@@chanhui"] = function(self)
    local cards = sgs.QList2Table(self.player:getHandcards())
    if #cards == 0 then return "." end
    self:sortByUseValue(cards, true)
    local ids = {}
    for _, candidate in ipairs(cards) do
        if not candidate:isEquipped() then
            table.insert(ids, candidate:getEffectiveId())
            if #ids >= 2 then break end
        end
    end
    if #ids == 0 then return "." end
    local target = jj_enemy(self, self.room:getOtherPlayers(self.player), "handcard2")
    if not target or target:getPile("chanhuiqu"):length() > 0 then return "." end
    return "#chanhuicard:" .. table.concat(ids, "+") .. ":->" .. target:objectName()
end

-- 武将策略索引：
-- 神黄盖：绝地覆盖敌方关键牌，保证三体力流失后仍能行动。
-- 帕拉丁：提高红色伤害牌价值，无独立按钮。
-- 新郭嘉：只有在保护友方且自身可承受时发动奇佐。
-- 司马昭：谋略拿判定牌，篡心按血量和手牌差选择偷牌或回血。
-- 孔融：礼让优先帮助缺牌友方，名士保护自己和高危友方。
-- 曹氏：手牌全黑时才发动资赋，娇容由锁定效果自动处理。
-- 王元姬：洞悉保护友方，谦谨把余牌补给缺牌友方。
-- 吕玲绮：麒麟弓作为高价值武器保留，疾驰命中后自动摸牌。
-- 天启者：圣矛翻面核心，复苏救可行动友方，限定技给核心额外回合。
-- 复仇者：高伤害换来人数优势，限定技只打击敌方核心。
