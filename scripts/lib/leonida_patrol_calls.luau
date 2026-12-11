-- Leonida Patrol: the dispatch calls, as data. Loaded by leonida_patrol.luau
-- with require(); add a call here, no code needed.
--
-- Fields of a call:
--   id            unique word; the radio plays "kind_<id>" if that clip exists
--   title, brief  what dispatch says (brief ending " near you." / " in your area."
--                 is rewritten to name the place when the call is across the map)
--   weight        how often it comes up compared to the others (default 1)
--   flee          chance the driver does not simply comply (see moods)
--   moods         optional exact chances { flee_early, flee_late, stall }; the rest
--                 complies. Without it the moods come from flee.
--   warrant, contraband   chances for the driver's record
--   stolen, dui, violation  flags the record and the citation checks use
--   start_pursuit the chase starts as soon as the suspect is found
--   record        fixed record fields, e.g. { license = "Suspended" }
--   far           false = always near the player (default: a place 300 m - 1.5 km away)
return {
    {
        id = "traffic", title = "Traffic violation", weight = 3,
        brief = "A driver just ran a red light near you.",
        flee = 0.08, warrant = 0.08, contraband = 0.2, violation = true,
    },
    {
        id = "reckless", title = "Reckless driver", weight = 2,
        brief = "A driver is speeding and weaving through traffic near you.",
        moods = { flee_early = 0.2, flee_late = 0.1, stall = 0.2 },
        warrant = 0.1, contraband = 0.25, violation = true,
    },
    {
        id = "stolen", title = "Stolen vehicle", weight = 2,
        brief = "A car reported stolen was seen in your area.",
        flee = 0.5, warrant = 0.15, contraband = 0.3, stolen = true,
    },
    {
        id = "dui", title = "Possible drunk driver", weight = 2,
        brief = "Callers report a car swerving across lanes.",
        moods = { flee_early = 0.1, flee_late = 0.1, stall = 0.25 },
        warrant = 0.05, contraband = 0.15, dui = true,
    },
    {
        id = "hitrun", title = "Hit and run", weight = 1.5,
        brief = "A car drove off after a crash near you.",
        moods = { flee_early = 0.35, flee_late = 0.2, stall = 0.1 },
        warrant = 0.15, contraband = 0.2, violation = true,
    },
    {
        id = "suspended", title = "Suspended license", weight = 1.5,
        brief = "A plate reader flagged a driver with a suspended license in your area.",
        moods = { flee_early = 0.1, flee_late = 0.15, stall = 0.15 },
        warrant = 0.1, contraband = 0.15, record = { license = "Suspended" },
    },
    {
        id = "expired", title = "Expired registration", weight = 1.5,
        brief = "A plate reader flagged a car with an expired registration near you.",
        moods = { flee_early = 0.05, flee_late = 0.05, stall = 0.2 },
        warrant = 0.05, contraband = 0.1, record = { registration = "Expired" },
    },
    {
        id = "fugitive", title = "Wanted fugitive", weight = 1.2,
        brief = "A driver with an active warrant was spotted.",
        flee = 0.4, warrant = 1.0, contraband = 0.4,
    },
    {
        id = "pursuit", title = "Pursuit in progress", weight = 1,
        brief = "Units need help: a suspect is fleeing at high speed.",
        flee = 1.0, warrant = 0.5, contraband = 0.5, start_pursuit = true,
    },
}
