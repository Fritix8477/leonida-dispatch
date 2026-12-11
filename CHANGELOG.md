# Changelog

## 0.3.0 (unreleased)

- **Dispatch voice:** calls are read out over the radio (Piper voice, radio
  filter) with the area, and dispatch asks for a free unit. Clips are made with
  `tools/make_dispatch_voice.py`; F4 toggle **Dispatch voice**.
- **Officer radio:** your officer answers with Florida Highway Patrol codes
  (10-8, 10-7, 10-51, 10-50 with area and tag, 10-31, 10-15, 10-98).
- **Traffic stops:** generated plates, license status, priors, warrants,
  registration, insurance and blood alcohol. New options: run the plate, ask
  questions, breathalyzer, frisk. Ten citation offences with fines; XP rewards
  checks that back the decision.
- **Document cards:** the driver's license (or ID card) and the vehicle
  registration appear top right during a stop.
- **New HUD:** no boxes; the game's own font over a soft shadow. Duty block top
  left, newest message bottom centre. Hidden on loading screens.
- **Light bar and siren:** L3 once = lights only, twice = lights and siren, as
  the game's own button. The lights stay on when you get out.
- **Order out of the vehicle:** the driver stays out (doors locked) and gets
  back in when released.
- **Uniform** survives script reloads and comes off on a new game.
- **Installer:** `Install.cmd` finds any VISE install, copies the mod and sets `vise.ini`.
- Fixes from a full review: wrong globals, the voice queue on duty changes,
  L3 only in police cars.

## 0.2.0

- Station icons, map markers named after the nearest impound, callouts,
  pursuits, prisoners and transport, XP and ranks, uniform on duty, duty kit.
