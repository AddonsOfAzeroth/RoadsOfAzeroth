# Roads of Azeroth

*by DinX* · WoW Forever (interface 16001)

A quest tracker with a smart quest route, a GPS with flight paths, a navigation arrow and the route on the world map. It used to be part of CasterKit (now **Casters of Azeroth**) and works on its own or together with **Casters of Azeroth** and **Scrum of Azeroth**.

## Features
- **Quest tracker**: a compact list with level colours, progress bars, turn-ins on top, quest item buttons, and folding per quest. You can resize it and it scales with the font size.
- **Smart route**: the fastest order of objectives and turn-ins. You can pick a strategy: balanced, turn in first, quest first or nearest. It learns your kill speed, drop rates and run speed, and can keep the route until you recalculate.
- **GPS**: your own stops plus the quest route, known flight paths when they save time, a panel with direction, distance and arrival time, the route on the minimap, and a stop list next to the world map.
- **Arrow** to the next stop or the selected quest.
- **Learned paths**: it remembers where you walk (account wide, all your characters) and the arrow follows those paths when that is shorter than going straight over unknown ground. `/roa trails` shows what it knows, `/roa trails clear` forgets it. The **Paths** button on the world map shows them as a heatmap (blue = once, red = your main roads).
  Paths you walk often count up to 30% shorter (main roads), and paths within 16 yards of each other count as one road. A continent holds 20,000 points; when it is full, once-walked side lanes fold into the busier road beside them (once per session, out of combat). A route search is spread over several arrow updates, and while you follow it, it searches again only every 10 seconds.
- **Travel journal**: a compact log per character of where you went, for the Roads page of your own analysis site (maps, heatmaps, replay, time per zone). On by default, switch it off under Learned paths in `/roa`. See *Travel journal data* below.
- **Route on the world map**: numbered stops with lines between them.
- **Ore nodes**: every ore node you mine is remembered (account wide, per map; casts close together count as one node with a count) and shown as a small dot on the world map and the minimap, coloured by ore. Click a dot: the arrow points there. Shift-click: forget it. Skinning is counted per zone (with the beast). Switch it on or off under *Gathering* in `/roa` (page Map and arrow).
- **Mining guide** (`/roa mining`): your Mining skill, the ore to mine now and until when, rare ores in the same places, the zones for your level and faction (nearest first), which bars give skill when you smelt, and when to visit the trainer. *Show me the way* points the arrow to the nearest good zone (a node you know there, else the middle of the zone). *Route: nodes here* puts up to 15 nodes you know in this zone in your GPS route (most visited first, skipping ore above your skill), in a short walking order. In the zone list, zones more than 3 levels above you are red. After updating, restart the game once (not just /reload): the .toc has new files.
- **Scrum of Azeroth**: epic groups, the sprint line and priority markers in the tracker. A locked route counts as the sprint.
- **UI scale**: follows the one UI scale of all Addons of Azeroth, like ElvUI's: the slider "UI scale (all Addons of Azeroth)" in Casters of Azeroth (General, 60%-150%); without Casters, the same choice on this add-on's own settings page. Windows stay where they are when the scale changes.

## Commands
- `/roa`: settings
- `/roa recalc`: plan the route again from where you are
- `/roa clear`: clear the GPS route
- `/roa unlock` / `/roa lock`: move the frames
- `/azeroth unlock` / `/azeroth lock`: without Casters of Azeroth, unlock or lock the frames of all Addons of Azeroth at once (the unlock above does the same then). Not in combat, not saved: after `/reload` everything is locked again. With Casters loaded, Casters' own lock applies, and `/azeroth unlock` unlocks that one.
- `/roa mining`: the mining guide; `/roa mining way`: the arrow to a good zone; `/roa mining route` / `/roa mining clear`: a route through the ore nodes here, or clear it
- `/roa nodes`: how many ore nodes it knows

## Within the rules
Only the official add-on API. It shows information and points the way; it never moves your character, accepts or turns in quests, or casts anything. For gathering it only reads your own casts and loot: it never mines, skins, loots or targets for you. WoW gives add-ons no terrain or path data, so paths are learned only from your own position while you walk.

## Coming from CasterKit
Your quest list, route, GPS and arrow settings, the learned kill and drop data, and the frame positions are copied over automatically on the first login.

## API
`RoadsOfAzeroth.API` (with a `version` field) offers `GetRoutePlan`, `IsRouteLocked`, `GetFrozenRoute`, `SetFrozenRoute`, `Recalculate`, `RequestReplan`, `LockRoute`, `GetRouteStrategies`, `GetRouteStrategy`, `SetRouteStrategy`, `HasTracker`, `SelectQuest`, `SelectedQuest`, `OpenQuest`, `AddStop`, `PointTo`, `ClearRoute`, `RegisterEpicProvider`, `NotifyEpicsChanged` and `ToggleConfig`. It also has CallbackHandler events: `ROA_ROUTE_CHANGED` and `ROA_ROUTE_RECALCULATED`.

Saved data lives in `RoadsOfAzerothDB` (account; learned paths in `trails`, the travel journal in `journal`, ore nodes and skinning in `gather`) and `RoadsOfAzerothCharDB` (character; groups `quests`, `nav`, `journal`, `map`, `arrow`, `questLearn`, `points`).

## Travel journal data
Saved in `RoadsOfAzerothDB.journal`:

```
journal = { version = 1,
  chars = { [playerGUID] = { name = "Name", class = "WARLOCK", pts = { "t,m,x,y,w,wy,wx,f", ... } } },
  maps  = { [uiMapID] = { n = name, p = parentMapID, k = mapType, w = continent, r = { y1, x1, y2, x2 } } },
  mapsDone = { build = "1.16.1.60000", count = 126 } }
```

One point is `time(),uiMapID,x,y,continent,worldY,worldX,flags`: x and y are 0..1 with 4 decimals (empty when the map has no position, for example in some dungeons), world yards with 1 decimal in `UnitPosition` order. Flags: `t` taxi, `m` mounted, `c` combat, `d` dead or ghost, `s` swimming, `g` gap (first point after a loading screen, a teleport or a jump of more than 40 yards: do not draw a line to it). A point is saved every 2 s while you move at least 4 yards (at once after 30 yards), on every map change, when a flag changes, and once when you die. At most 60000 points per character; when full the oldest 1000 go. `maps` holds every zone, city and other map under Kalimdor and the Eastern Kingdoms, the continents and Azeroth (when it has a rect), filled once at login and again only when the client build or the number of maps changes (`mapsDone = { build, count }`), plus every visited map and its parents; `r` is the world position of the map corners (0,0) and (1,1). Hidden (secret) values in combat are skipped.

---

## Nederlands

Een questlijst met een slimme questroute, een GPS met vliegroutes, een navigatiepijl en de route op de wereldkaart. Het hoorde vroeger bij CasterKit (nu **Casters of Azeroth**) en werkt alleen of samen met **Casters of Azeroth** en **Scrum of Azeroth**.

Typ `/roa` voor de instellingen. Je instellingen uit CasterKit worden bij de eerste keer inloggen vanzelf overgezet. Alleen de officiële add-on-API: de addon toont informatie en wijst de weg, maar beweegt nooit je personage en neemt nooit zelf quests aan of levert ze in.

**Geleerde paden**: de addon onthoudt waar je loopt (voor al je personages samen). De pijl volgt die paden als dat korter is dan rechtdoor over onbekend terrein. `/roa trails` toont wat hij kent, `/roa trails clear` vergeet het. De knop **Paden** op de wereldkaart toont ze als heatmap (blauw = één keer, rood = je hoofdwegen). Paden die je vaak loopt, tellen als hoofdweg (tot 30% korter), en paden binnen 16 yards van elkaar als één weg. Een continent bewaart 20.000 punten; is het vol, dan worden zijpaadjes die je één keer liep samengevoegd met de drukkere weg ernaast.

**Erts en mijnbouw**: elke ertsader die je hakt wordt onthouden (voor al je personages, per kaart) en verschijnt als stipje op de wereldkaart en de minimap. Klik op een stipje: de pijl wijst erheen. `/roa mining` opent de mijnbouwgids: je vaardigheid, welk erts nu en tot wanneer, de zones voor je level, welke staven vaardigheid geven bij het smelten, en *Wijs me de weg* naar de dichtstbijzijnde goede zone. Zones die meer dan 3 levels boven je liggen, staan in het rood. *Route: erts hier* zet tot 15 ertsplekken van deze zone in je GPS-route. Villen wordt per zone geteld. De eerste keer: start het spel helemaal opnieuw (een /reload is niet genoeg). Aan of uit onder *Verzamelen* in `/roa`.

**Reisdagboek**: per personage een compact logboek van waar je ging, voor de Roads-pagina op je eigen analysesite. Staat standaard aan; uitzetten kan in `/roa` onder Geleerde paden.

Roboto font: Apache License 2.0 (see `media/LICENSE-Roboto.txt`).
