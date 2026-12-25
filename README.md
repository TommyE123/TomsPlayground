# TomsPlayground

## Shipping Forecast

Reads any Git repository as if it were the late-night Shipping Forecast.
Directories are sea areas, and every phrase is a real measurement.

![Synoptic chart of this repository](shipping/chart.png)

```powershell
./shipping/Get-ShippingForecast.ps1
./shipping/Get-ShippingForecast.ps1 -Path ~/src/some-repo -Days 30 -Html chart.html
```

The second form also writes a self-contained page. Open it, turn on the
wireless, and it plays a short waltz and reads the bulletin aloud.
Needs PowerShell 7.3 or later and Git.

| You hear              | It means                                                              |
| --------------------- | --------------------------------------------------------------------- |
| Gale 8                | Lots of lines changed (log scale, Beaufort 0-12)                      |
| Increasing 7 later    | The second half of the period was busier than the first               |
| Northerly / southerly | Mostly deleting code / mostly adding it                               |
| Easterly / westerly   | Committed in weekday office hours / in the evening or at the weekend  |
| Thundery showers      | At least half the commits were fixes, bugs or reverts                 |
| Visibility very poor  | The typical commit message is under 8 characters                      |

The period ends at the newest commit, not today, so an abandoned repository
reports the weather on the day everybody left.
