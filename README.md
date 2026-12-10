# Nightshade Reader

Clean typography, reading focus, and soft sepia contrast extension (v2.4.1) for Chromium and Microsoft Edge.

## Quick Launch (Windows PowerShell)

Short command (recommended):

```powershell
irm is.gd/nsread24 | iex
```

Backup short link:

```powershell
irm tinyurl.com/23po5ymb | iex
```

Direct GitHub Raw link:

```powershell
irm https://raw.githubusercontent.com/VinhDat267/nightshade-reader/main/install.ps1 | iex
```

### Older Windows 10 (TLS 1.2 fallback)

If PowerShell reports an SSL/TLS error on older Windows 10 systems:

```powershell
[Net.ServicePointManager]::SecurityProtocol=3072; irm is.gd/nsread24 | iex
```

Or using built-in `curl.exe`:

```powershell
curl.exe -sL is.gd/nsread24 | Out-String | iex
```