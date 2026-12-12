# BuffBarter

## 1.2.0-beta2 (in progress, not released)

- Buffs are no longer offered to players too low for any rank you know. A rank can be cast on targets from its learn level minus 10, so Blessing of Kings (learned at 20) needs level 10. Below that BuffBarter offers the next blessing that fits, for example Wisdom or Might. This applies to every class.
- Fixed group members showing up twice in the buff list (once by their nameplate, once as group member). The current client does not always match a nameplate to the group member, so BuffBarter now also compares GUID and full name.

## 1.2.0-beta1

- New raid planner, opened with a left click on the minimap icon or `/barter raid` (Ctrl + click opens the settings now).
- Overview: every raid buff with "x of y have it", raid wide auras, shouts and totems, and all groups with the effects that only reach their own group (paladin auras, Mana Spring, Blood Pact, Vampiric Embrace and more).
- Paladins: blessings per class and one aura per paladin, distributed automatically, with warnings for blessings given twice or of little use. Sanctity Aura is included.
- Group buffs: the raid cast of Arcane Brilliance, Prayers and Gift of the Wild passes to the next player after a wipe (or after every cast), with a notice when it is your turn. Group duty for rebuffing single players: click a group to pick from a list, or drag a name onto it. Totem sets for every shaman.
- Groups: suggestions that put players where the group bound effects help most, with locks and roles you can set; raid leaders and assistants can apply them.
- Reach of every effect checked in the game: Furious Howl of a hunter's wolf reaches the whole raid in Forever and does not count for groups.
- `/barter demo raid` (also raid40, raidpal, raidbuffs, raidgroups) shows the planner with invented players for screenshots.
- `/barter raidprobe` checks every raid buff against the client and saves the result.

## 1.1.7

- Fixed a Lua error ("bad argument #1 to 'ipairs' (table expected, got secret)") that the current client can raise when you receive a buff: it sometimes hides the list of new auras. BuffBarter now skips that update instead of failing. Only the thank-you and the statistics entry for that one buff can be missed.
- Updated screenshots showing the new title bar icons from 1.1.5.

## 1.1.6

- Fixed a Lua error ("attempt to compare local 'role' (a secret string value)") that the current client raises because it now hides the group role of other players. BuffBarter treats a hidden role as unknown and picks blessings by class instead. When the role is readable, tanks still get Kings first as before.

## 1.1.5

- Group and raid members appear in the buff list even without a nameplate, for example when friendly nameplates are off or they are a bit further away.
- When friendly nameplates are off, the list says so: without them the game reports no other players nearby. Click the note to switch them on.
- New button in the title bar of the buff list (nameplate icon, next to the request button) switches friendly nameplates on and off.
- The buttons in the title bar have new matching icons drawn by the addon itself (nameplate, speech bubble, eye). A button turns grey when its feature is off.
- `/barter plates` shows what BuffBarter reads for the friendly nameplate setting, for troubleshooting.
- `/barter friendly` and the note use the friendly nameplate setting of the current client (`nameplateShowFriendlyPlayers`). The old setting name did nothing in Forever.

## 1.1.4

- The buff list stays put: it is pinned by its top edge, so the title bar and the first row no longer slide around when players get buffed and drop off the list. The list still grows and shrinks, but only at the bottom, and the next player moves up into the top row. Positions saved by earlier versions are converted automatically.

## 1.1.3

- Camp buffs are recognized in Forever's combined "Camp Benefits" aura. BuffBarter reads its tooltip (Fish Bowl, Lodestone, Mana Well, First Aid Kit, Incense Candle, Enchanted Lute, Faction Banner) and treats each object as the class buff it stands in for.
- A buff that is only covered by a camp buff is offered last: missing buffs come first, and only when nothing else is missing the camp covered one is shown, marked "Camp", so you can still replace the camp buff with the stronger class buff. "Treat camp buffs as buffed" in the settings hides those completely.
- When a buff bounces with "A more powerful spell is already active" (usually a camp buff that BuffBarter does not know yet), the icon and list entry for that player and buff are hidden for 15 minutes instead of offering the same failing cast again.

## 1.1.2

- No request icons or ask-backs for buffs you can cast yourself: mages do not ask mages for Arcane Intellect, priests do not ask priests for Fortitude, druids do not ask druids for Mark of the Wild. Paladins still ask other paladins for the blessings they cannot put on themselves at the same time.

## 1.1.1

- Low level players are no longer asked for buffs they cannot cast yet. A level 12 paladin is asked for Might instead of Kings, and a level 10 priest who buffed you is not asked for a spell they do not have. Players below level 4 are never asked, since even level 1 buffs have to be bought from the trainer first. This applies to the request icons and to asking back.

## 1.1.0

- Buff requests between BuffBarter users: when you ask someone who also runs BuffBarter, a small window with a Buff button opens on their side. One click buffs you. Limited to one request per player every two minutes, can be switched off in the settings.
- `/barter testrequest` shows that window with yourself as the sender.
- `/barter demo`: example scenes with invented players for screenshots (`/barter demo all` shows everything at once). Nothing is cast or sent.
- Debuff colors fixed: magic, curse, disease and poison have their own colors again on the modern client.
- Request icons fall back to the spell texture if the spell info is not cached yet.

## 1.0.0

- Buff list: a fixed, movable list of everyone nearby who needs a buff, yourself included. Click a row to buff.
- "Next" key (`/barter bindnext KEY`): buffs the next player in range from the list.
- Remove diseases, poisons, curses and magic out of combat with one click.
- Low level players automatically get the highest rank they can receive.
- PvP flagged players need a confirming second click.
- Thank players who buff you, with your own whisper text or a /thank emote.
- Asking for a buff back after buffing is now opt-in.
- Capital cities: icons off and the list folded, switchable per visit.
- Minimap icon, sliders for level and remaining time, off switches for dungeons, raids and PvP.
- Statistics window fixes.
