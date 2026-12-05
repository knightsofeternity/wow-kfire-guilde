-- KFIRE Guilde : les pages Événements (raids du site de la guilde et calendrier du jeu)
-- et Statistiques.
local _, ns = ...
local ui = ns.ui
local texte, bouton = ui.texte, ui.bouton
local OR, GRIS, VERT, ORANGE, ROUGE = ui.OR, ui.GRIS, ui.VERT, ui.ORANGE, ui.ROUGE

local COULEUR_GROUPE = { oui = VERT, peut = ORANGE, attente = OR, non = ROUGE }

local function texteEtat(code)
	local e = code and ns.ETATS_INSCRIPTION[code]
	if not e then return "" end
	return (COULEUR_GROUPE[e[2]] or GRIS) .. e[1] .. "|r"
end

local function texteType(e)
	if e.typeCal == "GUILD_ANNOUNCEMENT" then return "Annonce" end
	local t = ns.TYPES_EVENEMENT[e.typeEv] or ""
	if e.typeCal == "PLAYER" then t = t .. (t ~= "" and ", " or "") .. "invitation" end
	return t
end

-- ------------------------------------------------------------------ Événements

-- Deux vues : les raids du site de la guilde (Raids.lua, écrit par le client
-- KFIRE) et les événements du calendrier du jeu.
local vue            -- "raids" ou "calendrier"
local selection      -- clé de l'événement du calendrier choisi
local raidChoisi     -- id du raid du site choisi
local speChoisie = {} -- [id du raid] = clé de spé choisie avant le statut

local COULEUR_STATUT_RAID = {
	inscrit = VERT, retard = OR, remplacant = ORANGE, peutetre = ORANGE, absent = ROUGE, retire = GRIS,
}

local function texteStatutRaid(statut)
	return (COULEUR_STATUT_RAID[statut] or GRIS) .. (ns.LIBELLES_STATUT_RAID[statut] or tostring(statut or "")) .. "|r"
end

-- « Tank 2/2 », vert quand la cible est atteinte ; sans cible, le nombre seul.
local function part(nom, n, cible)
	if cible and cible > 0 then
		return nom .. " " .. (n >= cible and VERT or ORANGE) .. n .. "/" .. cible .. "|r"
	end
	return nom .. " " .. n
end

local function texteInscrits(raid)
	local parRole, autres = {}, {}
	for _, i in ipairs(raid.inscrits) do
		local nom = ui.couleurClasse(i.classe) .. ns.texteSite(i.nom) .. "|r"
		if i.statut ~= "inscrit" then
			nom = nom .. " " .. GRIS .. "(" .. (ns.LIBELLES_STATUT_RAID[i.statut] or ns.texteSite(i.statut)):lower() .. ")|r"
		end
		if i.statut == "absent" or not i.type then
			autres[#autres + 1] = nom
		else
			parRole[i.type] = parRole[i.type] or {}
			table.insert(parRole[i.type], nom)
		end
	end
	local lignes = {}
	for _, k in ipairs(ns.ORDRE_ROLES_RAID) do
		if parRole[k] then lignes[#lignes + 1] = OR .. ns.ROLES_RAID[k] .. "|r : " .. table.concat(parRole[k], ", ") end
	end
	if #autres > 0 then lignes[#lignes + 1] = OR .. "Autres|r : " .. table.concat(autres, ", ") end
	if #lignes == 0 then return GRIS .. "Personne n'est encore inscrit.|r" end
	return table.concat(lignes, "\n")
end

-- La fenêtre « Lien du raid » : les addons n'ouvrent pas de navigateur, l'URL
-- est sélectionnée pour être copiée.
local fenetreLien
local function montrerLien(url)
	if not fenetreLien then
		local f = CreateFrame("Frame", "KFireGuildeLien", UIParent, "BasicFrameTemplateWithInset")
		f:SetSize(460, 110)
		f:SetPoint("CENTER")
		f:SetFrameStrata("DIALOG")
		tinsert(UISpecialFrames, "KFireGuildeLien")
		texte(f, "GameFontNormal", 0, -6, "TOP"):SetText("Lien du raid")
		f.saisie = ui.saisie(f, 420, 20, -36)
		f.saisie:SetScript("OnEscapePressed", function() f:Hide() end)
		-- le lien ne se modifie pas : toute frappe le remet et le resélectionne
		f.saisie:SetScript("OnTextChanged", function(e)
			if e:GetText() ~= f.url then
				e:SetText(f.url)
				e:HighlightText()
			end
		end)
		texte(f, "GameFontDisableSmall", 20, -66):SetText("Ctrl+C pour copier, puis colle-le dans ton navigateur.")
		fenetreLien = f
	end
	fenetreLien.url = url
	fenetreLien.saisie:SetText(url)
	fenetreLien:Show()
	fenetreLien.saisie:SetFocus()
	fenetreLien.saisie:HighlightText()
end
ns.montrerLienRaid = montrerLien

ns.constructeurs.evenements = function(p)
	p.onglets = {}
	local x = 0
	for _, o in ipairs({ { "raids", "Raids de la guilde" }, { "calendrier", "Calendrier" } }) do
		local b = bouton(p, o[2], 150, function()
			vue = o[1]
			ns.db.reglages.vueEvenements = vue
			ns.rafraichirEvenements()
		end)
		b:SetPoint("TOPLEFT", x, 0)
		p.onglets[o[1]] = b
		x = x + 154
	end
	p.entete = texte(p, "GameFontNormal", 0, -30)
	p.liste = ui.liste(p, -48, 16, 24, 330, function(r)
		r.quand = texte(r, "GameFontHighlightSmall", 4, -2)
		r.titre = texte(r, "GameFontHighlight", 4, -12)
		r.etat = texte(r, "GameFontHighlightSmall", 240, -6)
		r:SetScript("OnClick", function(self)
			if not self.donnee then return end
			if vue == "raids" then
				raidChoisi = self.donnee.id
			else
				selection = self.donnee.cle
				ns.ouvrirEvenement(selection)
			end
			ns.rafraichirEvenements()
		end)
	end, function(r, e)
		if vue == "raids" then
			local inst = e.instance and e.instance.nom and ("  " .. ns.texteSite(e.instance.nom)) or ""
			r.quand:SetText(GRIS .. date("%a %d/%m %Hh%M", e.debut) .. inst .. "|r")
			r.titre:SetText((e.id == raidChoisi and OR or "") .. ns.texteSite(e.titre) .. "|r")
			local c = ns.monChoixRaid(e)
			r.etat:SetText(c and texteStatutRaid(c.statut) or "")
		else
			r.quand:SetText(GRIS .. date("%a %d/%m %Hh%M", e.quand) .. "  " .. texteType(e) .. "|r")
			r.titre:SetText((e.cle == selection and OR or "") .. e.titre .. "|r")
			r.etat:SetText(texteEtat(e.etat))
		end
	end)

	-- le détail d'un événement du calendrier, à droite
	local d = CreateFrame("Frame", nil, p)
	d:SetPoint("TOPLEFT", 345, -32)
	d:SetSize(315, 432)
	p.detail = d
	d.titre = texte(d, "GameFontNormalLarge", 0, 0)
	d.titre:SetWidth(315)
	d.quand = texte(d, "GameFontHighlight", 0, -22)
	d.description = texte(d, "GameFontHighlightSmall", 0, -44)
	d.description:SetWidth(315)
	d.compte = texte(d, "GameFontHighlightSmall", 0, -150)
	d.invites = texte(d, "GameFontHighlightSmall", 0, -170)
	d.invites:SetWidth(315)
	d.raison = texte(d, "GameFontDisableSmall", 0, -360)
	d.raison:SetWidth(315)
	d.boutons = {}
	x = 0
	for _, b in ipairs({ { "oui", "S'inscrire" }, { "peut", "Peut-être" }, { "non", "Se désinscrire" } }) do
		local bt = bouton(d, b[2], 100, function()
			if not selection then return end
			local ok, err = ns.repondreEvenement(selection, b[1])
			if not ok and err then ns.dire(err) end
		end)
		bt:SetPoint("TOPLEFT", x, -380)
		d.boutons[b[1]] = bt
		x = x + 104
	end
	bouton(d, "Calendrier du jeu", 150, function()
		if ns.basculer then ns.basculer() end
		ns.ouvrirCalendrierDuJeu()
	end):SetPoint("TOPLEFT", 0, -410)

	-- le détail d'un raid du site, à la même place
	local rd = CreateFrame("Frame", nil, p)
	rd:SetPoint("TOPLEFT", 345, -32)
	rd:SetSize(315, 432)
	p.raid = rd
	rd.titre = texte(rd, "GameFontNormalLarge", 0, 0)
	rd.titre:SetWidth(315)
	rd.quand = texte(rd, "GameFontHighlight", 0, -22)
	rd.meneur = texte(rd, "GameFontHighlightSmall", 0, -42)
	rd.meneur:SetWidth(315)
	rd.remplissage = texte(rd, "GameFontHighlightSmall", 0, -58)
	rd.inscrits = texte(rd, "GameFontHighlightSmall", 0, -80)
	rd.inscrits:SetWidth(315)
	rd.choix = texte(rd, "GameFontHighlightSmall", 0, -282)
	rd.choix:SetWidth(315)
	rd.specs = {}
	for i = 1, 4 do
		local b = bouton(rd, "", 76, function(self)
			if not raidChoisi or not self.cle then return end
			speChoisie[raidChoisi] = self.cle
			ns.rafraichirEvenements()
		end)
		b:SetPoint("TOPLEFT", (i - 1) * 79, -316)
		rd.specs[i] = b
	end
	rd.statuts = {}
	for i, st in ipairs(ns.STATUTS_RAID) do
		local b = bouton(rd, st[2], 100, function()
			if not raidChoisi then return end
			local ok, err = ns.inscrireRaid(raidChoisi, speChoisie[raidChoisi], st[1])
			if not ok and err then ns.dire(err) end
		end)
		b:SetPoint("TOPLEFT", ((i - 1) % 3) * 104, -346 - math.floor((i - 1) / 3) * 26)
		rd.statuts[st[1]] = b
	end
	rd.lien = bouton(rd, "Lien du raid", 150, function()
		local r = raidChoisi and ns.trouverRaid(raidChoisi)
		if r and r.url then montrerLien(r.url) end
	end)
	rd.lien:SetPoint("TOPLEFT", 0, -404)

	p:SetScript("OnShow", function()
		ns.demanderCalendrier()
		ns.rafraichirEvenements()
	end)
end

local function rafraichirCalendrier(p)
	local d = p.detail
	p.raid:Hide()
	d:Show()
	if not ns.calendrierDisponible() then
		p.entete:SetText(GRIS .. "Le calendrier du jeu n'est pas lisible par l'addon sur ce client.|r")
		p.liste.rafraichir({})
		d.titre:SetText("")
		return
	end
	local evs = ns.listeEvenements()
	p.entete:SetText(#evs == 0 and (GRIS .. "Aucun événement dans les 30 prochains jours.|r")
		or (#evs .. " événement(s) dans les 30 prochains jours"))
	p.liste.rafraichir(evs)
	local e
	for _, x in ipairs(evs) do if x.cle == selection then e = x end end
	if not e then
		d.titre:SetText(#evs > 0 and (GRIS .. "Choisis un événement.|r") or "")
		d.quand:SetText("") d.description:SetText("") d.compte:SetText("") d.invites:SetText("") d.raison:SetText("")
		for _, b in pairs(d.boutons) do b:Hide() end
		return
	end
	d.titre:SetText(e.titre)
	d.quand:SetText(date("%A %d/%m à %Hh%M", e.quand) .. "  " .. GRIS .. texteType(e) .. "|r")
	local det = ns.detailEvenement and ns.detailEvenement.cle == e.cle and ns.detailEvenement or nil
	if det then
		d.description:SetText((det.description or "") .. (det.createur and (GRIS .. "\nPar " .. det.createur .. "|r") or ""))
		local c = det.compte
		d.compte:SetText(("%s%d|r oui, %s%d|r peut-être, %s%d|r en attente, %s%d|r non"):format(
			VERT, c.oui, ORANGE, c.peut, OR, c.attente, ROUGE, c.non))
		local noms = {}
		for i, v in ipairs(det.invites) do
			if i > 24 then noms[#noms + 1] = GRIS .. "…|r" break end
			noms[#noms + 1] = ui.couleurClasse(v.classeFichier) .. ns.prenom(v.nom) .. "|r " .. texteEtat(v.etat)
		end
		d.invites:SetText(table.concat(noms, "\n"))
	else
		d.description:SetText(GRIS .. "Chargement du détail…|r")
		d.compte:SetText("") d.invites:SetText("")
	end
	local raison = ns.empechementReponse(e.cle)
	d.raison:SetText(raison and (GRIS .. raison .. "|r") or "")
	for _, b in pairs(d.boutons) do
		b:Show()
		if raison then b:Disable() else b:Enable() end
	end
end

local function rafraichirRaids(p)
	local rd = p.raid
	p.detail:Hide()
	rd:Show()
	local donnees, raids = ns.donneesRaids(), ns.listeRaids()
	if not donnees then
		p.entete:SetText(GRIS .. "Pas de raids du site : le client KFIRE les dépose dans l'addon.|r")
	elseif #raids == 0 then
		p.entete:SetText(GRIS .. "Aucun raid prévu sur le site.|r")
	else
		local maj = type(donnees.maj) == "number" and date(", à jour du %d/%m à %Hh%M", donnees.maj) or ""
		p.entete:SetText(#raids .. " raid(s) sur le site" .. maj)
	end
	p.liste.rafraichir(raids)
	local r
	for _, x in ipairs(raids) do if x.id == raidChoisi then r = x end end
	local function vider(message)
		rd.titre:SetText(message)
		rd.quand:SetText("") rd.meneur:SetText("") rd.remplissage:SetText("") rd.inscrits:SetText("") rd.choix:SetText("")
		for _, b in ipairs(rd.specs) do b:Hide() end
		for _, b in pairs(rd.statuts) do b:Hide() end
		rd.lien:Hide()
	end
	if not r then
		vider(#raids > 0 and (GRIS .. "Choisis un raid.|r")
			or (GRIS .. "Le client KFIRE met cette liste à jour toutes les 15 minutes ; le jeu la relit à la connexion ou au /reload.|r"))
		return
	end
	rd.titre:SetText(ns.texteSite(r.titre))
	rd.quand:SetText(date("%A %d/%m à %Hh%M", r.debut) .. (r.fin and date(" – %Hh%M", r.fin) or ""))
	local infos = {}
	if r.instance and r.instance.nom then
		infos[#infos + 1] = ns.texteSite(r.instance.nom) .. (r.instance.taille and (" (" .. r.instance.taille .. ")") or "")
	end
	if r.meneur then infos[#infos + 1] = "meneur : " .. ns.texteSite(r.meneur) end
	rd.meneur:SetText(GRIS .. table.concat(infos, ", ") .. "|r")
	local n, c = ns.remplissageRaid(r)
	rd.remplissage:SetText(part("Tank", n.tank, c.tank) .. "   " .. part("Soins", n.heal, c.heal) .. "   "
		.. part("DPS (mêlée+distance)", n.dps, c.dps))
	rd.inscrits:SetText(texteInscrits(r))

	local classe = ns.maClasse()
	local choix = ns.monChoixRaid(r)
	if not speChoisie[r.id] and choix and choix.classe == classe and choix.spe ~= "" then speChoisie[r.id] = choix.spe end
	local texteChoix = ns.texteChoixRaid(r)
	if not classe then texteChoix = texteChoix .. GRIS .. "\nClasse du personnage inconnue : inscription impossible.|r" end
	rd.choix:SetText(texteChoix)
	local spes = ns.SPES[classe or ""] or {}
	for i, b in ipairs(rd.specs) do
		local s = spes[i]
		if s then
			b.cle = s[1]
			b:SetText(s[2])
			b:SetAlpha(speChoisie[r.id] == s[1] and 1 or 0.45)
			b:Show()
		else
			b.cle = nil
			b:Hide()
		end
	end
	for code, b in pairs(rd.statuts) do
		b:SetAlpha((choix == nil or choix.statut == code) and 1 or 0.6)
		b:Show()
		if classe then b:Enable() else b:Disable() end
	end
	if r.url then rd.lien:Show() else rd.lien:Hide() end
end

function ns.rafraichirEvenements()
	local p = ns.pages.evenements
	if not p or not p:IsShown() then return end
	if not vue then
		vue = ns.db.reglages.vueEvenements or (ns.donneesRaids() and "raids" or "calendrier")
	end
	for code, b in pairs(p.onglets) do b:SetAlpha(code == vue and 1 or 0.6) end
	if vue == "raids" then rafraichirRaids(p) else rafraichirCalendrier(p) end
end

-- /ke raids
function ns.montrerRaids()
	vue = "raids"
	ns.ouvrir("evenements")
	ns.rafraichirEvenements()
end

ns.surSignal("evenements", function() ns.rafraichirEvenements() end)
ns.surSignal("evenement", function() ns.rafraichirEvenements() end)
ns.surSignal("raids", function() ns.rafraichirEvenements() end)

-- ------------------------------------------------------------------ Statistiques

local CASE_L, CASE_H = 22, 18

ns.constructeurs.stats = function(p)
	p.entete = texte(p, "GameFontNormal", 0, 0)
	texte(p, "GameFontNormalSmall", 0, -24):SetText("Semaine type : membres en ligne, en moyenne, par jour et par heure")
	for h = 0, 23, 3 do
		texte(p, "GameFontDisableSmall", 80 + h * CASE_L, -42):SetText(h .. "h")
	end
	p.cases = {}
	for j = 1, 7 do
		texte(p, "GameFontHighlightSmall", 0, -60 - (j - 1) * (CASE_H + 2)):SetText(ns.JOURS[j])
		p.cases[j] = {}
		for h = 1, 24 do
			local t = p:CreateTexture(nil, "ARTWORK")
			t:SetSize(CASE_L - 2, CASE_H)
			t:SetPoint("TOPLEFT", 80 + (h - 1) * CASE_L, -56 - (j - 1) * (CASE_H + 2))
			p.cases[j][h] = t
		end
	end
	texte(p, "GameFontNormal", 0, -210):SetText("Les 5 meilleurs créneaux")
	p.meilleurs = texte(p, "GameFontHighlight", 0, -232)
	p.legende = texte(p, "GameFontDisableSmall", 0, 0, "BOTTOMLEFT")
	p.legende:SetText("Chaque membre qui a l'addon relève le nombre de membres en ligne toutes les 10 minutes. Les relevés sont gardés 8 semaines.")
	p:SetScript("OnShow", function() ns.rafraichirStats() end)
end

function ns.rafraichirStats()
	local p = ns.pages.stats
	if not p or not p:IsShown() then return end
	local grille, max, jours = ns.semaineType()
	p.entete:SetText(("%d membres en ligne maintenant ; %d jour(s) de relevés"):format(ns.compterEnLigne(), jours))
	for j = 1, 7 do
		for h = 1, 24 do
			local v, t = grille[j][h], p.cases[j][h]
			if v and max > 0 then
				t:SetColorTexture(0.25, 0.63, 1, 0.15 + 0.85 * v / max)
			else
				t:SetColorTexture(0.3, 0.3, 0.3, 0.15)
			end
		end
	end
	local lignes = {}
	for i, c in ipairs(ns.meilleursCreneaux(5)) do
		lignes[i] = ("%d. %s de %dh à %dh : %.1f en ligne"):format(i, ns.JOURS[c.jour], c.heure, (c.heure + 1) % 24, c.moyenne)
	end
	p.meilleurs:SetText(#lignes > 0 and table.concat(lignes, "\n") or (GRIS .. "Pas encore de relevé. Reviens dans quelques heures.|r"))
end

ns.surSignal("presence", function() ns.rafraichirStats() end)
