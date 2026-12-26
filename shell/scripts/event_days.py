"""How events look in the list of a day, for both calendar sources."""

ALL_DAY = "All day"


def label(first, last, day):
    """A timed event on one of the days it takes up."""
    if day == first.date():
        return first.strftime("%H:%M")
    return "→ " + last.strftime("%H:%M") if day == last.date() else ALL_DAY


def order(row):
    """All-day events, then the ones that began earlier, then the rest by time."""
    return row["day"], row["time"] != ALL_DAY, not row["time"].startswith("→"), row["time"]
