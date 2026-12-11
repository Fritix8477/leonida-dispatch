<h1 align="center">Leonida Patrol</h1>

<p align="center">
  <b>Play GTA VI as a police officer.</b><br>
  Go on duty at your station, take dispatch calls, pull drivers over, check their papers,<br>
  write tickets, chase the ones who run and drive the ones you arrest back to the station.
</p>

<p align="center">
  <img alt="GTA VI 1.0.2.1" src="https://img.shields.io/badge/GTA%20VI-1.0.2.1-EC3A9F?style=flat-square">
  <img alt="Built for VISE 0.4.0" src="https://img.shields.io/badge/built%20for-VISE%200.4.0-2b3240?style=flat-square">
  <img alt="Luau" src="https://img.shields.io/badge/Luau-script-2b3240?style=flat-square">
  <img alt="Status: work in progress" src="https://img.shields.io/badge/status-work%20in%20progress-2b3240?style=flat-square">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-2b3240?style=flat-square">
</p>

---

Leonida Patrol is a police mod for GTA VI, written as a Luau script for
[VISE](https://github.com/letilav0/VISE). Dispatch talks to you over the radio,
your officer answers with real Florida Highway Patrol 10-codes, and every
traffic stop ends with a decision you have to justify.

> [!NOTE]
> Work in progress, no release yet. What changed is in the [changelog](CHANGELOG.md),
> what comes next in the [roadmap](ROADMAP.md).

> [!WARNING]
> Some parts have not been played through in the game yet: the driving AI
> (pull over, flee), "Order out of the vehicle", keeping the light bar on when
> you get out, the document cards and the new HUD. Expect bugs there.

## Install

You need GTA VI **1.0.2.1** on PC and **[VISE](https://github.com/letilav0/VISE) 0.4.0** or newer
with `enable_overlay = true` in `vise.ini`.

1. Install VISE first (run `Install-VISE.cmd` from the VISE Runner Bundle). Any
   runner or game folder works.
2. Download this repo (**Code** -> **Download ZIP**) and unpack it.
3. Double-click **`Install.cmd`**. It searches your drives for VISE (the folder
   with `vise_core.dll`), asks which one if it finds several, copies the mod
   into its `scripts` folder and sets `enable_overlay = true` and
   `max_source_bytes = 262144` in `vise.ini` (a backup is kept as
   `vise.ini.leonida-backup`). Your saved progress is never touched.

   ```
   Install.cmd                      search and install
   Install.cmd -Target "D:\Game"    install into that folder
   Install.cmd -Uninstall           remove the mod (keeps your saved data)
   ```

To install by hand instead, set those two `vise.ini` values and copy this
repo's `scripts` folder into the `scripts` folder next to your runner `.exe`:

   ```
   scripts\
   ├── leonida_patrol.luau      the script VISE loads
   └── leonida_patrol\
       ├── police_station.png   station icons
       ├── sheriff_station.png
       └── voice\               dispatch and officer radio clips (.opus)
   ```

Then start the game and look in `vise.log` for `leonida_patrol: loaded`.

The script hot-reloads: save a change and it is live in the game within a second.

## First time

1. Drive to a police station or a sheriff's office. Key Lento Police Department
   is built in.
2. Press **F4** -> **Extensions & Custom Menus** -> **Leonida Patrol** and pick
   **Add police station here** or **Add sheriff's department here**.
   Up to 32 stations are saved.
3. Stand at a station and use the **GO ON DUTY** prompt, or press **Alt+P**.

## Controls

| Action | Keyboard | Controller |
| :--- | :--- | :--- |
| Go on / off duty (at the station) | Alt+P | LB + D-pad Down |
| Accept a dispatch call | Alt+Y | D-pad Right (while a call is waiting) |
| Pull over (the callout car, or the car in front of you) | Alt+E | D-pad Left (on duty) |
| End the current callout | Alt+X | LB + D-pad Left |
| Call prisoner transport | Alt+T | RB + D-pad Right |
| Show / hide the HUD | Alt+H | F4 menu (RB + D-pad Left opens it) |
| Light bar only / all off (in a police car) | Alt+L | L3 once |
| Lights and siren / siren off (in a police car) | Alt+K | L3 twice quickly |

## Features

### Duty

- **On duty** at any station you marked. The police ignore you and your wanted level stays at zero.
- **Uniform:** you put on the uniform of the nearest officer on foot (same sex,
  within 50 m). Your own clothes come back when you go off duty.
- **Duty kit:** full health, all six armour zones and a refilled magazine.
  **Restock at the station** does it again.
- **Police cars** near you are unlocked, so there is no hotwiring.
- **Light bar and siren** on L3, as in the game. The lights stay on when you get out.
- **Career:** XP from Cadet to Captain; arrests, citations and pursuits are kept between sessions.

### Dispatch and radio

Every 45 to 110 seconds dispatch sends a call: traffic violation, stolen
vehicle, drunk driver, wanted fugitive or a pursuit in progress. Dispatch reads
it out over the radio with the area and asks for a free unit. Your officer
answers with Florida Highway Patrol codes:

| Moment | Your officer | Dispatch |
|---|---|---|
| On / off duty | 10-8 / 10-7 | Copy |
| Call accepted | 10-51, en route | |
| Traffic stop | 10-50, area and tag in NATO phonetics | Tag check result |
| Pursuit | 10-31 | All units |
| Arrest | 10-15, one in custody | Copy |
| Stop cleared | 10-98 | Copy |

The voices are made with [Piper](https://github.com/rhasspy/piper) and a radio
filter (`tools/make_dispatch_voice.py`). Turn them off in the F4 menu
(**Dispatch voice**).

### Traffic stops

Walk up to the driver and use **TALK**. The menu:

| Option | What happens |
|---|---|
| Ask for license and ID | The driver's license appears top right: name, address, date of birth, number, status, warrant, priors |
| Run the plate | The registration appears: owner, registration, insurance, stolen |
| Ask questions | Five questions; nervous or drunk drivers answer differently |
| Breathalyzer test | Blood alcohol content against the 0.08 % limit |
| Frisk the driver | After ordering them out |
| Search the vehicle | Contraband or nothing |
| Order out of the vehicle | The driver steps out and stays out |
| Issue a citation | Ten offences from a red light ($150) to DUI ($1,000) |
| Arrest / Let them go | |

XP depends on whether you were right. A citation backed by a check you made
pays more; ticketing or arresting an innocent driver costs XP.

### Pursuits and prisoners

- Some drivers run when you pull them over. Ram them until the engine is
  wrecked, or box them in.
- An arrested suspect waits cuffed with a yellow marker. Get in your car near
  them and they climb in the back. Drive to a station to book them, or call
  prisoner transport (less XP).

### Stations

Police stations get a blue shield, county sheriff's offices a gold star badge,
drawn over the station between 6 m and 100 m away. On the map they get a white
(police) or yellow (sheriff) marker, named after the nearest police impound
("Key Lento Police Department").

## Limits

- Suspects are real drivers from the traffic around you. If there is no
  traffic nearby, dispatch says it lost the suspect.
- The driving AI commands come from research signatures that are not verified
  for 1.0.2.1. Each group switches itself off after an error
  (`driving ai '...' off` in `vise.log`).
- A script cannot give weapons. Use vise-menu's weapon loadout presets
  (they no longer crash in VISE 0.4.0).
- The game has no plate-text or zone-name native: tags are made up per stop,
  areas come from a list of named places.

Your stations, XP and stats are saved in `scripts\.data\leonida_patrol.json`.

## Credits and licenses

- Code: [GPL-3.0](LICENSE).
- Dispatch voice (`voice\*.opus` except `j_*`): Piper voice
  [en_US-lessac-high](https://huggingface.co/rhasspy/piper-voices/tree/main/en/en_US/lessac/high),
  trained on the Blizzard 2013 Lessac data
  ([license](https://www.cstr.ed.ac.uk/projects/blizzard/2013/lessac_blizzard2013/license.html)).
- Officer voice (`voice\j_*.opus`): Piper voice
  [en_US-ryan-high](https://huggingface.co/rhasspy/piper-voices/tree/main/en/en_US/ryan/high),
  trained on RyanSpeech, **CC BY-NC-SA 4.0**: no commercial use.
- 10-codes: the Florida Highway Patrol list on RadioReference.
- Built on [VISE](https://github.com/letilav0/VISE) and its UI kit.
