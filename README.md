# Custom Widgets

<p>
<img src="screenshot1.png" alt="screenshot1.png" width="250"/>
<img src="screenshot2.png" alt="screenshot2.png" width="250"/>
<img src="screenshot3.png" alt="screenshot3.png" width="250"/>
</p>

## About
I wanted to create a fancy weather widget for my Lock Screen using OpenWeatherMap's [API](https://openweathermap.org/api), however, I didn't know where to start, so I created all these other (simpler) widgets to learn how to make them and also explore their different capabilities. If you like this app or found it useful, I would appreciate if you starred it or even shared it with your friends. I also don't expect to work on this too much more, as I am quite satisfied with the end result.

## Acknowledgments
Some of the widgets are heavily inspired by [pawello2222's](https://github.com/pawello2222/WidgetExamples) example widgets. However, I have modified a good bit of the syntax such that the widgets are simpler and more concise. The fancy weather widget I mentioned earlier was inspired by the [Windy](https://apps.apple.com/us/app/windy-com-weather-radar/id1161387262) weather app's lock screen widget, but I have improved upon it by adding more detail. Additionally, two of the widgets are heavily inspired by [rushhiii's](https://github.com/rushhiii/Scriptable-iOSWidgets) scriptable widgets but are implemented independently. The live widget is built on [Bryce Bostwick's](https://github.com/brycebostwick/WidgetAnimation) proof of concept for animating a widget with nothing but public APIs, and packs its frames the way [Caden Warren's](https://github.com/cifyr/motionary) Motionary does. 

## Usage
If you would like to use the weather widget, you will need your own OpenWeatherMap API token. You can get one [here](https://home.openweathermap.org/subscriptions/unauth_subscribe/onecall_30/base), which allows for up to free 1000 calls a day, and any additional calls are very cheap. However, 1000 calls is more than this app will ever make, given that it only updates every half an hour for a max of around 50 times a day. Also, you must ensure this app and widgets have access to your location such that the weather widget can display the local weather. If the app is unable to determine your location, it will just fall back to New York City. You should be prompted to share your location with the app upon the first install. <br>
If you would like to use the GitHub widget, you will need your own GitHub classic token. On GitHub, go to settings, then developer settings, and finally personal access tokens, or click [here](https://github.com/settings/tokens). Generate a classic token with the `read:user` and `read:org` scopes and copy it as its only shown once. I am assuming you already have an account as you are currently viewing this repository. If no token is provided, or an incorrect username is entered, this widget will not function properly. <br>
If you would like to use the flights widget, you do not actually need a token. This is because both of the APIs it calls for flight information, [adsb.lol](https://api.adsb.lol/docs) and [adsbdb.com](https://www.adsbdb.com/), are free and require no key. However, the flights widget uses your current location to find nearby airplanes, and falls back to the last saved one or New York City. <br>
If you would like to use the pedometer widget, you do not need a token either, as the step count comes from the device itself. However, you must allow the app access to motion and fitness data, which you should be prompted for the first time you open it. Without that access, or on a device with no motion sensor such as the simulator, the widget shows question marks instead of numbers. Note that iOS only keeps this data for the past seven days, though the widget only ever asks about today. <br>
Tapping a widget opens the app it mirrors. The Calendar (both the home and lock screen ones), Pedometer, Flights, and GitHub widgets go straight through to Calendar, Fitness, Flightradar24, and GitHub respectively. The weather widget is split, where the top third opens the app's location page and the lower two thirds opens Apple's Weather app. Clock and Calculator are the exception, as neither answers to any URL scheme, so those four widgets route through a helper shortcut named `Widget Opener` instead, which you can add [here](https://www.icloud.com/shortcuts/43c6af4dc15f480ea39cd422f7dc3688). Without it, those taps land in Shortcuts rather than the app. Keep the name as it arrives, since that name is how the app finds it. <br>
The app itself has some functionality. There are five pages that you can switch between, the first of which lists all the widgets and shows a short overview of their functionalities upon tapping. Please see the list below for the full details and functionalities of each specific widget. The second screen is a brief tutorial on how to add widgets to your home screen, with a link to Apple's full guide and to the helper shortcut. The third screen has your current location, including latitude, longitude, and accuracy. There is a large map, with the place name using the reverse geolocation API underneath. The fourth screen is where the text that can be deep linked will be displayed and where text for the notes widget can be entered. The last screen has miscellaneous information, including the app icons in their different rendering modes, and brief instructions for both API keys. <br>
Perhaps the most useful features of the app are the settings and debug pages, which can be accessed from the toolbar. The former contains configuration details for widgets that require an API and information on your device location/connection. The latter displays fetch timing, cached values, and more. This is useful for debugging purposes if you are having issues with any of the widgets or want to check what the app is storing.

## List
There are 23 widgets total, 20 for your home screen and 3 for your lock screen. Screenshots of some of the widgets are at the top of this file.

#### Home Screen
* Calculator Widget - A working calculator that mirrors the default app. All buttons from the normal scientific mode are present, and the result is saved so it survives a reload. Created to take interactive widgets further.
* 2048 Widget - Play a full game of 2048 directly on your home screen. There is an arrow on each edge to slide the tiles, reset in the top left, and undo in the top right, with the score in the bottom left and your best in the bottom right.
* Audio Widget - Play and pause music directly in the background. There is no need to even open the app. The default song is none other than Never Gonna Give You Up by Rick Astley, but this can easily be changed by replacing `song.mp3` inside of `Resources`.
* Count Widget - Interact with buttons to increment or reset a counter. The data is saved locally such that even if the widget is removed, the counter will still persist. Created to learn about App Intents and interactive widgets.
* Clock Widget 1 - Display one of three various analog clocks. Choose which one by long-pressing and editing the widget. The second hand ticks again, baked into a font by `Tools/make_clock_hand_font.py` since the private rotation API broke in iOS 26.3.
* Clock Widget 2 - Display digital clocks shown in various formats, including in 12 and 24 hour time and also with seconds. Created to learn about updating entries at a scheduled time, in this case, every minute.
* Timer Widget - Set a countdown by the minute, then press play to start. The time turns red when there are only 10 seconds left, and once it has ended, the text switches to the word "end". It's kind of an evolution of the clock widget above.
* Pedometer Widget - Shows your steps, miles, and floors climbed today. It reads the step counter the device already keeps, resets the counts at midnight, and saves the last reading in case a query is refused.
* Birthday Widget - Shows a user's life progress based on their birthday. One of the newer widgets, where a user can enter their name, birthday, and life expentancy, and it will show approximately how much is left.
* Rock Paper Scissors Widget - Throw against the widget and see who wins. Pick a object and the bot will immediately answers with one of its own, then tell you whether you won, lost, or drew. Simply clear the round to play again.
* Flights Widget - Lists the three closest flights overhead. Each flight contains information on the airline, flight number, route, aircraft type, distance, and altitude across three lines. It refreshes roughly every five minutes and caches for six hours.
* Month Widget - Display the current month and page through the ones on either side. Created to familiarize myself with LazyVGrids and recreate a native widget, but with control over the design and formatting.
* Moon Widget - Shows the current moon phase and how much is lit. The phase is calculated on device from the length of a lunation, so it works without a network connection. Each phase has a corresponding icon to be displayed alongside.
* Progress Widget - Shows how far you are through the day, week, month, and year. It is also sort of an evolution of the Birthday widget, and was created to learn about progress views and how they function.
* Input Widget - Displays inputted text that can be deep linked. Press and hold on the widget to edit the input text. Tap on the widget to have the text be deep linked and show up within the main app. Created to learn about configuration intents.
* Notes Widget - Displays text you write in the app, updated live. This the opposite of deep linking featured in the previous widget. Created to learn about app groups and shared storage between the app and widgets.
* Achievements Widget - Track your use of these widgets and unlock badges for it. A widget about the widgets, it counts the days you have been active, the widgets you have added, and the taps you have given them, with eight badges to light up.
* GitHub Widget - Shows contribution graph and profile stats for a user. Enter the username of someone on GitHub to view information about them, including commit and pull request count. Created to learn about fetching data from an API.
* Live Widget - Plays a looping rickroll animation, which shouldn't be possible. The frames are baked into fonts and driven by a ticking timer. Swap the GIF with `Tools/make_animation_fonts.py` (requires Python, Pillow, and fontTools).
* Image Widget - Displays an extra large image of Minecraft. This only works on iPhones as the iPad version is not portrait. The picture can be swapped by replacing `minecraft.png` in `Assets.xcassets`.

#### Lock Screen
* Storage Widget - A circular widget that shows how much storage is free on your phone. The ring is the share of the disk that is still free, and the gigabytes left are written inside, rounded to one decimal place.
* Calendar Widget - A rectangular widget with the days of the week above three rows of dates. The current week is always in the middle, with the previous week above and the next week below. Days from a different month are dimmed.
* Weather Widget - Displays the 4-day weather forecast for your location. It has the most going on by far, so it is detailed separately below.

#### Weather Widget
* A lock screen widget that displays the 4-day weather forecast for your current location, which is in the top left of the widget. The top right shows your location, but in latitude and longitude, pulled directly from Apple's location services. Note that while the reverse geolocation may fail and thus the placename is incorrect, the coordinates should still update, and it is the coordinates that are used to fetch the weather. The bottom left shows the current temperature and conditions, something Windy's widget does not have. The bottom right also shows the time since the weather was last fetched. Each fetch occurs ~30 minutes after the previous one.
* If the app is unable to fetch the most recent weather because your device is in airplane mode or not connected to Wi-Fi/cellular, it will keep on displaying the forecast from the last successful fetch, while retrying every 10 minutes instead of the usual 30. The saved forecast is good for about a week, with each day dropping off the front as it passes, so the four columns only run out if you stay offline that long. The current temperature and condition expire three hours after the last successful fetch and are replaced with ?s. If nothing usable is left, everything shows as ?s until a fetch succeeds. You can also manually refresh the weather within the debug page.
* The middle section of the widget is split into four sections, with each one corresponding to a subsequent day. Below the day of the week are the high and low temperatures for that day, as well as the average condition expected. Underneath that is the percentage chance that it will rain, where one filled raindrop means that there is an additional 20% chance for rain. If none of the raindrops are filled, it should be a day without rain. I have found this to sometimes be slightly inaccurate. This is not an issue with my code but with the data received from the API call.
* The squiggly line behind each day is a rough approximation of what the temperature will look like throughout the day, starting in the morning and extending into the night. Please note that even though it is only interpolating the four data points from the API, I have found it to still be quite accurate.
* You can choose whether the weather (haha) displays in Celsius or Fahrenheit. To do this, tap on the widget while customizing your lock screen. This will invoke a menu to select your preferred unit. In this same menu, you can also have the weather use a custom location instead of your current one. Simply enable the toggle and type in your desired coordinates. If they are invalid, the fall back location is also New York City.

## Improvements
I know that I said I wouldn't update this app more, but I did anyway, either because Apple changed something or I had the time. Here is a list of the most recent changes.

#### June 2025
* The design of the month widget has been brought more inline with the native one.
* All of the widgets have been updated to render better with tinted appearances.
* The app icon has been simplified to take full advantage of the new liquid glass.
* You no longer need to manually input your OpenWeatherMap API key into the code, as it can now be set using App Intents in the same menu as the weather unit and location.

#### July 2026
* Five new widgets have been added and are detailed about above.
* All widegts now support dark mode and will adapt automatically.
* Fixed the known bug and completed the to-do list, which was nagging me.
* Page layout has been updated to include infomation about the API keys as well as contain a dedicated section for (reverse) deep linking.

#### August 2026
* Seven new widgets have been added, including three interactive and one animated.
* The first page has been revamped and the app now uses a tab bar instead of page dots.
* The weather widget now saves its forecast and fetches more intelligently.
* Code has been condensed and all of the widgets are now fully commented.
* Appearance has been standardized across all widgets, specifically font weight and size.
* A settings and a debug page have been added to the top toolbar.

#### September 2026
* A pedometer widget has been added, which reads the device's own step count.
* The analog clock has a second hand again and has been brought closer to the real widget.
* The timer widget's length is now set on the widget itself, up to an hour.
* The month widget can be paged forward and back, returning to the current month on the hour.
* The flights widget finds far more airline logos and marks cargo flights as freight.

#### December 2026
* Two new lock screen widgets have been added, which are Storage and Calendar.
* The app now supports landscape, with more columns on wider screens.
* The flights widget now uses your own location instead of the weather widget's.
* The calculator widget keeps exact results instead of rounded ones.

## Installation
1. Clone this repository or download it as a zip folder and uncompress it.
2. Open up the `.xcodeproj` file, which should automatically launch Xcode.
3. You might need to change the signing of the app from the current one.
4. If it is not already selected, choose the `WidgetsExtension` scheme.
5. Click the `Run` button near the top left of Xcode to build and install.
6. To add/view the widgets, please refer to Apple's official [support guide](https://support.apple.com/en-us/118610).

#### Prerequisites
Hopefully this goes without saying, but you need Xcode, which is only available on Macs.

#### Notes
You can run this app on the Xcode simulator or connect a physical device. <br>
The device must be either an iPhone or iPad running iOS 27.0 or newer.

## SDKs
* [SwiftUI](https://developer.apple.com/xcode/swiftui/) - Helps you build great-looking apps across all Apple platforms.
* [WidgetKit](https://developer.apple.com/documentation/widgetkit) - Extend the reach of your app by creating widgets.
* [AppIntents](https://developer.apple.com/documentation/appintents) - Make your app’s actions discoverable with system experiences.
* [Charts](https://developer.apple.com/documentation/charts) - Construct and customize charts on every Apple platform.
* [CoreLocation](https://developer.apple.com/documentation/corelocation/) - Obtain the geographic location and orientation of a device.
* [Combine](https://developer.apple.com/documentation/combine) - Customize handling of asynchronous events using event-processing.
* [CoreMotion](https://developer.apple.com/documentation/coremotion) - Process accelerometer, gyroscope, pedometer, and environment-related events.
* [MapKit](https://developer.apple.com/documentation/mapkit) - Display map imagery and determine placemarks for coordinates.
* [AVFoundation](https://developer.apple.com/documentation/avfoundation) - Work with audiovisual assets and configure audio playback.

## Bugs
If you find any, feel free to open up a new issue or even better, create a pull request fixing it.

#### Resolved
- [x] App may crash when it is unable to determine device location, such as on an airplane.
- [x] App is laggy/stutters when swiping to the location page because the map may be loading.
- [x] Weather place names truncated when too long instead of auto-condensing to fit.
- [x] The app and the widgets named locations differently, now they share the same logic.
- [x] The month widget dimmed the wrong columns in calendars that do not start on Sunday.
- [x] The input widget cut its deep linked text at an ampersand, now the whole string arrives.
- [x] The app lacked the audio background mode, specifically for the audio widget.
- [x] The location page map could open on the wrong place, now it waits for your location.

## To-Do List
- [x] Update app icons to support iOS 18 appearances
- [x] Add the ability to set a custom weather location
- [x] Improve the user interface of the main app itself
- [x] Have the API Key be inputted using App Intents
- [x] Show question marks instead of 0s for null data

## Contributors
Sachin Agrawal: I'm a self-taught programmer who knows many languages and I'm into app, game, and web development. For more information, check out my website or Github profile. If you would like to contact me, my email is [github@sachin.email](mailto:github@sachin.email).

## License
This package is licensed under the [MIT License](LICENSE.txt).
