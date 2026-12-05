-- KFIRE Guilde : les raids du site de la guilde (www.guilde-ke.fr) et les
-- inscriptions faites en jeu.
--
-- Le site est la source de vérité. Le client KFIRE écrit Raids.lua
-- (KFireGuildeRaids) au démarrage puis toutes les 15 minutes ; le jeu ne le relit
-- qu'au chargement de l'interface (connexion ou /reload). Un clic en jeu est
-- rangé dans KFireGuildeDB.raidsInscriptions ; le client l'envoie au site quand
-- le jeu écrit ses SavedVariables (/reload ou déconnexion).
--
-- Rien ne passe par le réseau de l'addon.
local _, ns = ...

local DEJA_COMMENCE = 3 * 3600   -- un raid commencé depuis moins de 3 h reste dans la liste
local VIE_CHOIX = 60 * 86400     -- un choix local de plus de 60 jours est oublié
local MAX_RAIDS = 50

-- Les spés de chaque classe, avec les clés du site (RosterSpes::FOREVER).
ns.SPES = {
	WARRIOR = { { "armes", "Armes" }, { "fureur", "Fureur" }, { "protection", "Protection" } },
	PALADIN = { { "sacre", "Sacré" }, { "protection", "Protection" }, { "vindicte", "Vindicte" } },
	HUNTER = { { "betes", "Bêtes" }, { "precision", "Précision" }, { "survie", "Survie" } },
	ROGUE = { { "assassinat", "Assassinat" }, { "combat", "Combat" }, { "finesse", "Finesse" } },
	PRIEST = { { "discipline", "Discipline" }, { "sacre", "Sacré" }, { "ombre", "Ombre" } },
	SHAMAN = { { "elementaire", "Élémentaire" }, { "amelioration", "Amélioration" }, { "resto", "Restauration" } },
	MAGE = { { "arcanes", "Arcanes" }, { "feu", "Feu" }, { "givre", "Givre" } },
	WARLOCK = { { "affliction", "Affliction" }, { "demonologie", "Démonologie" }, { "destruction", "Destruction" } },
	DRUID = { { "equilibre", "Équilibre" }, { "ours", "Ours" }, { "chat", "Chat" }, { "resto", "Restauration" } },
}

-- Les choix d'inscription, dans l'ordre des boutons.
ns.STATUTS_RAID = {
	{ "inscrit", "Inscrit" }, { "remplacant", "Remplaçant" }, { "retard", "Retard" },
	{ "peutetre", "Peut-être" }, { "absent", "Absent" }, { "retire", "Me retirer" },
}
ns.LIBELLES_STATUT_RAID = {
	inscrit = "Inscrit", remplacant = "Remplaçant", retard = "En retard",
	peutetre = "Peut-être", absent = "Absent", retire = "Retiré",
}
ns.ROLES_RAID = { tank = "Tanks", heal = "Soins", melee = "Mêlée", range = "Distance" }
ns.ORDRE_ROLES_RAID = { "tank", "heal", "melee", "range" }

-- Les statuts qui remplissent le raid.
local COMPTE = { inscrit = true, retard = true }

local function nombre(v) return type(v) == "number" and v or nil end
local function chaine(v) return type(v) == "string" and v or nil end

-- « | » ouvre un code de couleur dans les textes du jeu : un texte du site l'affiche tel quel.
function ns.texteSite(t)
	return (tostring(t or ""):gsub("|", "||"):gsub("[\r\n]+", " "))
end

function ns.libelleSpe(classe, spe)
	for _, s in ipairs(ns.SPES[classe or ""] or {}) do
		if s[1] == spe then return s[2] end
	end
	return spe
end

-- Le jeton de classe du personnage connecté (« PRIEST »), nil si le jeu ne le donne pas.
function ns.maClasse()
	if not UnitClass then return nil end
	local ok, _, jeton = pcall(UnitClass, "player")
	if ok and ns.SPES[jeton] then return jeton end
	return nil
end

-- ------------------------------------------------------------------ lecture

-- Le contenu de Raids.lua, nil si le client ne l'a pas écrit.
function ns.donneesRaids()
	local r = KFireGuildeRaids
	if type(r) ~= "table" or type(r.raids) ~= "table" then return nil end
	return r
end

local function lireInscrit(i)
	if type(i) ~= "table" or not chaine(i.nom) then return nil end
	return {
		nom = i.nom, classe = chaine(i.classe) or "", spe = chaine(i.spe) or "",
		type = ns.ROLES_RAID[i.type] and i.type or nil, statut = chaine(i.statut) or "inscrit",
		ordre = nombre(i.ordre) or 0,
	}
end

local function lireRaid(r)
	if type(r) ~= "table" then return nil end
	local id, debut = nombre(r.id), nombre(r.debut)
	if not id or not debut or not chaine(r.titre) then return nil end
	local raid = {
		id = id, titre = r.titre, debut = debut, fin = nombre(r.fin), meneur = chaine(r.meneur),
		url = chaine(r.url), cibles = {}, inscrits = {},
	}
	if type(r.instance) == "table" then
		raid.instance = { nom = chaine(r.instance.nom), taille = nombre(r.instance.taille) }
	end
	if type(r.cibles) == "table" then
		for _, k in ipairs({ "tank", "heal", "dps" }) do raid.cibles[k] = nombre(r.cibles[k]) or 0 end
	end
	if type(r.inscrits) == "table" then
		for _, i in ipairs(r.inscrits) do
			local x = lireInscrit(i)
			if x then raid.inscrits[#raid.inscrits + 1] = x end
		end
		table.sort(raid.inscrits, function(a, b) return a.ordre < b.ordre end)
	end
	if type(r.moi) == "table" and chaine(r.moi.statut) then
		raid.moi = {
			personnage = chaine(r.moi.personnage), classe = chaine(r.moi.classe) or "",
			spe = chaine(r.moi.spe) or "", statut = r.moi.statut,
		}
	end
	return raid
end

-- Les raids à venir (et ceux commencés depuis moins de 3 h), par date.
function ns.listeRaids()
	local d = ns.donneesRaids()
	local res = {}
	if not d then return res end
	local limite = time() - DEJA_COMMENCE
	for _, r in ipairs(d.raids) do
		local raid = lireRaid(r)
		if raid and (raid.fin or raid.debut) >= limite and #res < MAX_RAIDS then res[#res + 1] = raid end
	end
	table.sort(res, function(a, b)
		if a.debut ~= b.debut then return a.debut < b.debut end
		return a.id < b.id
	end)
	return res
end

function ns.trouverRaid(id)
	for _, r in ipairs(ns.listeRaids()) do
		if r.id == id then return r end
	end
end

-- Mon choix pour ce raid : celui fait en jeu s'il est plus récent que Raids.lua,
-- sinon celui que connaît le site. Renvoie choix, "local" | "site" (ou nil).
function ns.monChoixRaid(raid)
	local choix = ns.db and ns.db.raidsInscriptions and ns.db.raidsInscriptions[raid.id]
	local d = ns.donneesRaids()
	local maj = d and nombre(d.maj) or 0
	if type(choix) == "table" and (nombre(choix.quand) or 0) > maj then return choix, "local" end
	if raid.moi then return raid.moi, "site" end
	return nil
end

-- Remplissage par rôle : inscrits (inscrit ou en retard) et cibles, mêlée et distance ensemble.
function ns.remplissageRaid(raid)
	local n = { tank = 0, heal = 0, dps = 0 }
	for _, i in ipairs(raid.inscrits) do
		if COMPTE[i.statut] and i.type then
			local k = (i.type == "melee" or i.type == "range") and "dps" or i.type
			n[k] = n[k] + 1
		end
	end
	return n, raid.cibles
end

-- ------------------------------------------------------------------ inscription

-- Range mon choix ; le client KFIRE l'envoie au site au prochain /reload ou à la déconnexion.
function ns.inscrireRaid(id, spe, statut)
	local raid = ns.trouverRaid(id)
	if not raid then return nil, "raid introuvable" end
	if not ns.LIBELLES_STATUT_RAID[statut] then return nil, "choix inconnu : " .. tostring(statut) end
	local classe = ns.maClasse()
	if not classe then return nil, "classe du personnage inconnue" end
	if statut ~= "retire" then
		local connue = false
		for _, s in ipairs(ns.SPES[classe]) do if s[1] == spe then connue = true end end
		if not connue then return nil, "choisis d'abord ta spé" end
	end
	ns.db.raidsInscriptions[id] = {
		personnage = ns.prenom(ns.moi()), classe = classe, spe = spe or "", statut = statut, quand = time(),
	}
	ns.signaler("raids")
	return true
end

-- « Ton choix : Inscrit, Ombre (envoyé au site au prochain /reload ou à la déconnexion) »
function ns.texteChoixRaid(raid)
	local c, origine = ns.monChoixRaid(raid)
	if not c then return "Pas encore inscrit." end
	local t = ns.LIBELLES_STATUT_RAID[c.statut] or tostring(c.statut)
	if c.statut ~= "retire" and c.spe and c.spe ~= "" then t = t .. ", " .. ns.libelleSpe(c.classe, c.spe) end
	if origine == "local" then
		return "Ton choix : " .. t .. " (envoyé au site au prochain /reload ou à la déconnexion)"
	end
	local perso = c.personnage and (" avec " .. ns.texteSite(c.personnage)) or ""
	return "Sur le site : " .. t .. perso .. "."
end

-- ------------------------------------------------------------------ ménage

ns.surSignal("charge", function()
	local db = ns.db
	db.raidsInscriptions = type(db.raidsInscriptions) == "table" and db.raidsInscriptions or {}
	local limite = time() - VIE_CHOIX
	for id, c in pairs(db.raidsInscriptions) do
		if type(c) ~= "table" or (nombre(c.quand) or 0) < limite then db.raidsInscriptions[id] = nil end
	end
end)
