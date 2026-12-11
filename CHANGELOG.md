# Changelog

All notable changes to Leonida Patrol. Versions follow `MAJOR.MINOR.PATCH`;
until 1.0.0 every new feature step raises the middle number.

Things marked *(experimental)* use game functions that are not fully verified
yet: if something misbehaves, please open an issue with your `vise.log`.

## 0.6.0 – 2026-12-11

### Added
- **Your work survives mod updates.** A running traffic stop, your prisoners,
  your patrol partner and the call you are driving to are kept when the script
  reloads (a new version is installed while the game runs).
- **Test calls** (F4 → *Leonida Patrol: test calls*): start a call right away
  with a chosen suspect: runs at once, floors it at the stop, ignores you until
  the siren, cooperative, pursuit, wanted fugitive, or a call across the map.
- **Four new calls:** reckless driver, hit and run, suspended license, expired
  registration.
- Calls now come up with different frequency (traffic violations most often,
  pursuits least).

### Changed
- Dispatch calls are now plain data in `scripts/lib/leonida_patrol_calls.luau`:
  new calls can be added there without touching the code.
- Losing a rank now says **Demotion** instead of "Promotion".

### Fixed
- A call without its own radio clip no longer switches the dispatch voice off
  for the rest of the session.

## 0.5.0 – 2026-12-11

### Added
- **Calls across the map:** dispatch sends you to a real place (shop, gas
  station, bar, bank) 300 m – 1.5 km away. A yellow marker shows the way on the
  map and on screen; the suspect is found when you get there.
- **Suspects behave differently:** some run as soon as they see your lights,
  some pull over and then floor it when you walk up, some ignore you until the
  siren is on, most comply.
- **Dispatch updates during a chase:** heading, area and speed every 15 s.
- **Use of force:** shooting a suspect or prisoner without cause brings
  Internal Affairs, −500 XP and a 5-minute suspension from duty. A fleeing
  suspect with a warrant is only reviewed (−100 XP).
- Officers near you no longer react to your drawn gun while you are on duty
  *(experimental)*.

### Fixed
- Suspects can be targeted again (the "can't aim" symbol on suspects).
- Pursuits no longer end after 3 seconds when the fleeing car is slow to start.
- Talking to drivers of tall trucks: the car's distance counts too, and a stuck
  talk menu is reset by the stop key.

## 0.4.0 – 2026-12-11

### Added
- **Patrol partner** *(experimental)*: walk up to an officer, talk (TALK
  prompt or D-pad Left) and ask them to ride with you. They follow you, get in
  your car, wait on command and can be dismissed.
- **New HUD "call first":** the active call as headline, status chips (ON DUTY,
  PURSUIT, CALL WAITING), the next step with controller buttons, messages in the
  lower third that fade in and out.
- **Prisoners** stay in the car and are walked to the station door when you
  arrive *(experimental)*.
- The light bar can stay on while you are out of the car if your partner takes
  the wheel *(experimental)*.

### Changed
- The mod is split into several files under `scripts/lib/`
  (`leonida_patrol_*.luau`); the installer copies them.
- The stop key (D-pad Left / Alt+E) opens the talk menu within 6 m of a stopped
  driver, also for tall trucks.

## 0.3.0 – 2026-12-11

### Added
- **Dispatch voice:** calls are read out over the radio with the area, and
  dispatch asks for a free unit (F4 toggle *Dispatch voice*).
- **Officer radio:** your officer answers with Florida Highway Patrol codes
  (10-8, 10-7, 10-51, 10-50 with area and tag, 10-31, 10-15, 10-98).
- **Traffic stops:** generated plates, license status, priors, warrants,
  registration, insurance and blood alcohol. Run the plate, ask questions,
  breathalyzer, frisk. Ten citation offences with fines; XP rewards checks that
  back the decision.
- **Document cards:** the driver's license (or ID card) and the vehicle
  registration appear top right during a stop.
- **Light bar and siren:** L3 once = lights only, twice = lights and siren, like
  the game's own button.
- **Order out of the vehicle:** the driver stays out and gets back in when
  released.
- **Installer:** `Install.cmd` finds any VISE install, copies the mod and sets
  `vise.ini`.

### Changed
- The uniform survives script reloads and comes off on a new game.

## 0.2.0

- Station icons, map markers named after the nearest impound, callouts,
  pursuits, prisoners and transport, XP and ranks, uniform on duty, duty kit.
