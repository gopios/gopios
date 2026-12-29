#!/usr/bin/env python3
import json
import urllib.request

# Weather codes to icon mapping
WEATHER_CODES = {
    "113": "☀️", # Sunny/Clear
    "116": "⛅", # Partly Cloudy
    "119": "☁️", # Cloudy
    "122": "☁️", # Overcast
    "143": "🌫️", # Mist
    "176": "🌦️", # Patchy rain nearby
    "179": "🌨️", # Patchy snow nearby
    "182": "🌨️", # Patchy sleet nearby
    "185": "🌨️", # Patchy freezing drizzle nearby
    "200": "⛈️", # Thundery outbreaks nearby
    "227": "💨", # Blowing snow
    "230": "❄️", # Blizzard
    "248": "🌫️", # Fog
    "260": "🌫️", # Freezing fog
    "263": "🌦️", # Patchy light drizzle
    "266": "🌦️", # Light drizzle
    "281": "🌧️", # Freezing drizzle
    "284": "🌧️", # Heavy freezing drizzle
    "293": "🌦️", # Patchy light rain
    "296": "🌧️", # Light rain
    "299": "🌧️", # Moderate rain at times
    "302": "🌧️", # Moderate rain
    "305": "🌧️", # Heavy rain at times
    "308": "🌧️", # Heavy rain
    "311": "🌧️", # Light freezing rain
    "314": "🌧️", # Moderate or heavy freezing rain
    "317": "🌨️", # Light sleet
    "320": "🌨️", # Moderate or heavy sleet
    "323": "🌨️", # Patchy light snow
    "326": "🌨️", # Light snow
    "329": "❄️", # Patchy moderate snow
    "332": "❄️", # Moderate snow
    "335": "❄️", # Patchy heavy snow
    "338": "❄️", # Heavy snow
    "350": "🌨️", # Ice pellets
    "353": "🌦️", # Light rain shower
    "356": "🌧️", # Moderate or heavy rain shower
    "359": "🌧️", # Torrential rain shower
    "362": "🌨️", # Light sleet showers
    "365": "🌨️", # Moderate or heavy sleet showers
    "368": "🌨️", # Light snow showers
    "371": "❄️", # Moderate or heavy snow showers
    "374": "🌨️", # Light showers of ice pellets
    "377": "🌨️", # Moderate or heavy showers of ice pellets
    "386": "⛈️", # Patchy light rain in area with thunder
    "389": "⛈️", # Moderate or heavy rain in area with thunder
    "392": "⛈️", # Patchy light snow in area with thunder
    "395": "❄️", # Moderate or heavy snow in area with thunder
}

import os
import urllib.parse

# Opt-in external geolocation / weather lookup (set GOPIOS_WEATHER_LOCATION or GOPIOS_WEATHER_ENABLE=1)
location = os.environ.get("GOPIOS_WEATHER_LOCATION", "").strip()
enabled = os.environ.get("GOPIOS_WEATHER_ENABLE", "0").strip() == "1" or bool(location)
if not enabled:
    print(json.dumps({"text": "", "tooltip": "Weather disabled (set GOPIOS_WEATHER_LOCATION or GOPIOS_WEATHER_ENABLE=1)"}))
    raise SystemExit(0)

try:
    loc_path = urllib.parse.quote(location) if location else ""
    req = urllib.request.Request(f"https://wttr.in/{loc_path}?format=j1", headers={'User-Agent': 'Mozilla/5.0'})
    with urllib.request.urlopen(req, timeout=8) as response:
        data = json.loads(response.read().decode())

        current = data['current_condition'][0]
        temp = current['temp_C']
        desc = current['weatherDesc'][0]['value']
        code = current['weatherCode']

        icon = WEATHER_CODES.get(code, "🌡️")

        # Generate tooltip (use real newlines; json.dumps handles JSON escaping)
        tooltip = "🌍 Weather Forecast\n-----------------\n"
        tooltip += f"Status: {desc}\n"
        tooltip += f"Temp: {temp}°C (Feels like: {current['FeelsLikeC']}°C)\n"
        tooltip += f"Humidity: {current['humidity']}%\n"
        tooltip += f"Wind: {current['windspeedKmph']} km/h\n\n"

        # Next days forecasts
        for day in data['weather'][:3]:
            date = day['date']
            max_t = day['maxtempC']
            min_t = day['mintempC']
            day_desc = day['hourly'][4]['weatherDesc'][0]['value'] # Midday
            tooltip += f"📅 {date}: {min_t}°C to {max_t}°C | {day_desc}\n"

        out = {
            "text": f"{icon} {temp}°C",
            "tooltip": tooltip.strip()
        }
        print(json.dumps(out))
except Exception as e:
    print(json.dumps({"text": "✨ N/A", "tooltip": f"Error fetching weather: {str(e)}"}))
