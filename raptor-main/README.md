Kim paki-basa

## Supabase
So far gamit ko yung supabase ko ang mga table nya lang ay yung routes, trips, stops, stop_times, at shapes

## Changes

== All Pages ==
1. GTFS caching - Cache sa local device ni user
   Cons: mabagal sa unang launch ng app
   Pros: mabilis na sa susunod less supabase fetches

2. Mapbox Map as map tile (ang cute kasi)
   a. Defined bounding box nung map para di makapunta sa ibang bansa
   b. Added heading puck, indicator sa live location ni user kung san nakaharap phone nya
   c. May defined boundaries yung Metro Manila out of the box. Meron din sa google kaso mas visible sa mapbox
   
== Commute Page ==
1. Commute Algorithm change to RAPTOR algorithm
   https://www.microsoft.com/en-us/research/wp-content/uploads/2012/01/raptor_alenex.pdf
   a. Once na input ang origin at destination location, may circle to capture yung mga malalapit na routes. Kapag walang nakita,
      mag-eextend yung circle up 50 km radius.

2. Places API and Geocoding for address autocomplete
   a. Filtered to PH and results
   b. Uses regex to further filter addresses, dapat may "Metro Manila", in short, wala na makikitang addresses beyond Metro Manila si user

3. Added recents tab para madisplay yung mga recently selected addresses ng user

4. UI changes para mas malaki yung mapa, hindi masyado cluttered ang screen

Missing features so far:
a. Fare rate
b. Distance ng mga transit na sasakyan
c. Yung start navigation feature

== Routes Page ==
1. Search Field muna with options to search for PUV routes. Returns a list tile with trailing favorites button
2. Favorite routes are saved sa main Routes Page
3. Map tile renders only when user selected a specific route

Missing features so far:
a. Filter list by transit type (bus, jeep, train...)

== Profile Page == 
Wala pa ko ginagawa dito
