# Getting started

From nothing to driving in about 15 minutes.

## 1. Install the tools (free)

| Tool | Where | Notes |
|---|---|---|
| **Godot 4.7** (or any newer 4.x) | [godotengine.org/download](https://godotengine.org/download) | Pick the standard **Godot Engine** download, not ".NET". There's no installer: unzip it and run it. On a Mac, drag it into Applications. |
| **GitHub Desktop** | [desktop.github.com](https://desktop.github.com) | Sign in with your GitHub account. |
| A gamepad (optional) | Any Xbox-style controller | Plug it in. A keyboard works fine too. |

## 2. Get the project

1. In GitHub Desktop: **File → Clone repository** and pick `aaronrsiphone/bodgeworks`.
2. Switch to the branch you're working on with the **Current branch** dropdown.
3. Whenever you want the latest changes, click **Fetch origin** and then **Pull**.

## 3. Open it in Godot

1. Start Godot. In the Project Manager click **Import**, browse to the cloned folder, and pick `project.godot`.
2. The first time, Godot spends a few seconds importing files. That's normal.
3. Press **F5** (or the ▶ Play button, top right). You start in the garage. Press **G** to drive.

## The garage

The game starts in the **garage**, with the Buggy ready to change.

The garage is made to work for someone who can't read yet: every button is a picture. The bottom bar has a photo of each part, and the tools down the left side are pictures. Hover over any button to see its name and key.

| Do this | How |
|---|---|
| Pick a part | Click its photo in the bottom bar, or press 1–9 for the first nine (the number is in the corner) |
| Add a part | The **block with a green plus** tool (or Esc). Left-click: the see-through ghost shows where it goes and snaps onto the face of the part you point at. Red means it can't go there. |
| Remove a part | The **red bin** tool (or X): now a left click removes. The part under the mouse turns red first, so you can see what will go, along with anything that was only held on by it: that falls off too (you'll see it drop through the floor). Right-click also removes, in any mode. Ctrl+Z puts it all back. |
| Rotate the part | Three buttons, so a part can sit any way up, like a dice: **turn** (blue ring, or R) spins it round; **tip** (orange arch, or T) tips it over away from you, so a spring or propeller points down or up; **roll** (green circle, or Y) rolls it sideways, so a Flat Wing stands on its edge as a **rudder**. Wheels always roll forwards. |
| Wire a part to a button | The **red push button** tool (or B). Left-click a spring to give it button 1, then 2, then 3, then off. Right-click unwires it. |
| Paint a part | The **palette and brush** (or P). Pick a colour, then click panels. Mirror paints matching panels together; Ctrl+Z undoes the stroke. The last swatch restores the original colours. Saved vehicles and their photos keep the paint. |
| Turn the camera | Right-drag, or Q/E and the arrow keys |
| Zoom / slide | Scroll wheel / middle-drag |
| Mirror mode | The **two triangles** button, or M. A blue line appears down the middle of your vehicle, and every part you add or remove gets a twin on the other side (a second ghost shows where). Ctrl+Z undoes both at once. |
| Undo | The **yellow back arrow**, or Ctrl+Z |
| Start again | The **broom**. (Undo brings it back.) |
| Drive it! | The big **green arrow** (top right), or G. Press G again to come back. |

**With a gamepad** (Xbox layout), you can build without touching the mouse. As soon as you press a pad button, a round cursor appears, and small pad-button names show on the buttons they work (X on the bin, Y on turn, LB and RB on the parts either side of yours, and so on). Touch the mouse or keyboard and they go away.

| Do this | Gamepad |
|---|---|
| Move the cursor | Left stick (tilt a little to aim carefully). The D-pad steps it about one cell. |
| Click | A. Over the garage it does what a left click does (add, remove or wire). Over a button it presses it, so the cursor can reach every picture: tip, roll, wire, save, load, missions. |
| Remove the part under the cursor | B (like right-click) |
| Remove mode on / off | X |
| Turn the part | Y (for tip and roll, point at their buttons and press A) |
| Pick the previous / next part | LB / RB |
| Turn the camera / zoom | Right stick / triggers (right zooms in, left zooms out) |
| Mirror mode | Press the right stick in |
| Undo | Back / View |
| Drive it! | Start / Menu |

Rules: parts must touch the vehicle (really touch: a block floating above a thin plate doesn't count), a vehicle can have at most 60 parts, and the yellow arrow on the floor points to the front.

## The stunt playground

The green GO button opens the playground. Try your build immediately:

- **Gold hoop:** drive or fly through it. The next hoop turns gold; finished hoops turn mint green. Finish all seven for a bonus. The high hoop follows the original jump ramp, so experiment with speed, wings or a flying build.
- **Stars and numbers:** rewards close together increase the multiplier, up to ×4. The thin mint bar shows how long you have to keep the chain going. Earn stars at 1,000, 3,000 and 6,000 points. Your best score and longest landed jump survive closing the game.
- **Jump picture:** land a jump upright to bank the distance. Try changing the weight, wheel spacing or wings, then compare. Flipping with R doesn't count as a jump.
- **Mint chevrons:** a boost strip. **Orange chevrons:** a launch strip. Both are on the east lane. Drive off a strip and back onto it to trigger it again.
- **Ten pins:** the west lane is a giant bowling alley. Knock the pins down with a vehicle or a loose toy. The pin button rebuilds them.
- **Giant ball and red goal:** push the ball into the goal, or invent a machine to carry or throw it there.
- **Toy photos at bottom right:** add a ball, crate, barrel, plank or ramp in front of you. Use a winch or grabber to arrange the loose props; ramps face the way you're driving. The bin clears the toys you added. There can be 24 at once; the oldest goes when you add another.

**F / RB** adds the selected toy. **V / D-pad up** picks the next one; the RB badge shows your selection. **T / D-pad down**, or the yellow reset picture at top right, starts a fresh run with the hoops, ball and pins restored. Your records stay. The speaker turns reward sounds on or off. **G / Start** takes you back to the garage. **Tab / Back** still changes starter vehicles.

The island and Special Delivery keep their own objectives. Playground scores are separate from mission medals.

Vehicles with wired parts also show **numbered push buttons** between the speed panel and the toy photos. Click to fire a spring or toggle a claw; hold to reel a winch or power a part. They use the same controls as keys 1, 2, 3 and the controller's A, X, B.

**The pictures at the top left** tell you how your vehicle is doing (hover for numbers):
- Blocks with a bar: how many of your 60 parts you've used.
- A boat on the waves: it floats. A grey block sinking: it sinks.
- A speedometer with an orange bar: motor power for its weight. Longer bar = faster.
- A battery with a green bar: how long the battery lasts.
- A part with a **red cross** over it: you need one! (No seat, no electric motor, or nothing to make it move.)
- The push button with a red **?**: a spring, winch, grappling hook, grabber or ballast tank isn't wired to a button yet.
- Blocks with a red number: that many parts aren't touching the vehicle (from an older save), so they'll fall off when you drive.
- A car leaning over with a red **!**: it's **tippy**. Its weight is high up, or the wheels are close together for how high it is, so it may fall over. Spread the wheels out, or build lower.

**Seeing how it will behave.** The garage draws a few helpers on your vehicle:
- **The red ball** is the vehicle's **centre of mass**: where all its weight is, as if it were squashed into one point. A thin line drops from it to a red ring on the floor. Heavy parts (motors, batteries) pull it towards them. If the ring isn't between the wheels, or the ball is high up, the vehicle tips over easily. The ball is exactly where the driving physics puts it.
- **Orange arrows** on propellers show which way each one pushes. Longer = stronger. A propeller that's off to one side pushes the vehicle round in a circle.
- **A red outline** goes round the part the mouse is pointing at: that's the part a right click would remove (with its twin in mirror mode).
- **Hover over a part's photo** in the bottom bar to see its card: a weight (how heavy it is), a boat or a sinking block (whether it floats, and how much it holds up in water), and a sentence about what it does.

### Thin parts

Not every part fills a whole cell:

- **Plate**: a thin floor at the bottom of its cell.
- **Wall**: a thin wall at the back of its cell. Turn it with R to put it on another side.
- **Tray**: a plate with a low rim on two sides. Turn four of them with R so the rims point outwards, and they make a 2 × 2 box that's just right for a crate.

Thin parts stick onto one side of a cell, so the rest of the cell is still free. Click the top of a plate and the next part goes in the plate's own cell, sitting right on it (no gap). A cell can hold one normal part plus thin parts on different sides, like a plate under a block and a wall behind it.

Things slide easily on your vehicle, so a crate on a flat plate slides off the first time you turn. The tray's rim is what keeps it in.

**Accessory buttons:** some parts do something when you press a button while driving. Wired parts show a coloured number above them (1 green, 2 blue, 3 red, like the gamepad's A, X and B). Several parts can share a button, so two springs on button 1 fire together.

The **Spring** does something once each time you press its button:
- It kicks out its orange foot in the direction it faces.
- Point it **down** (tip it until it faces the floor) and it kicks the ground, so the vehicle jumps.
- Point it forwards and it kicks crates away.
- After a kick it needs a second to reload.

Load the **Hopper** starter to try one: 1 jumps, 2 kicks.

**Propellers and wheels can be wired too.** Normally they run when you press W. Wired to a button, they ignore W and run flat out **while you hold** that button. So you can have propellers that only push when you want them to, like a booster.

**Flying (drones and helicopters).** The seat has a little **flight computer**, like a real drone's. When your propellers are strong enough to lift the whole vehicle, it flies it for you (it starts the first time you press W, or a propeller's button):
- It keeps the vehicle **level**, giving more push to the low side.
- It **balances** the weight, so the vehicle doesn't tip even when it's heavier at one end.
- **A/D spin it round**, and it stops the spin when you let go.
- **Height**, if the propellers **aren't wired:** W climbs, S goes down, and letting go **hovers**.
- **Height**, if they **are wired** to a button: hold it to climb, and let go to float gently down. W/S then tilt the propellers to fly **forwards and backwards**.

If your propellers can't lift the vehicle (a car with one propeller on top), the flight computer leaves them alone: wire them to a button and they're boosters.

Load the **Drone** starter to try it: hold 1 to go up, W to fly forwards, A/D to turn. Let go of 1 to come down.

### Body parts

Four big parts take up several cells each. They're bodies to build on:

| Part | Size (cells, wide × high × long) | What's special |
|---|---|---|
| **Submarine Hull** | 2 × 2 × 5 | Floats, with a seat, an electric motor, a battery and ballast tanks inside. Put a **Ducted Screw** on the socket in the middle of its tail and it's a submarine. Wire it to a button to dive (see **Ballast** below). |
| **Plane Body** | 1 × 1 × 5 | Light, with a seat, an electric motor and a battery inside. Add wings, wheels and propellers. |
| **Helicopter Cabin** | 2 × 2 × 3 | A seat, an electric motor and a battery inside. Put a **Main Rotor** on the socket in the middle of its roof, or air propellers pointing up. |
| **Tail Boom** | 1 × 1 × 3 | A light girder to reach out the back, for a tail rotor or a tail. |

A big part starts at the cell you click and goes right, up and back from there (R turns it). Right-click any bit of it to remove the whole thing.

**Sockets (mounts):** some places a part belongs aren't on the grid. The middle of the Submarine Hull's tail is between two cells, so nothing could go there. So the hull has a **socket** there. Pick the **Ducted Screw** (a big water propeller in a blue ring) and the free sockets glow light blue; move the mouse near one and the screw snaps onto it; click to put it on. The Ducted Screw only goes on a socket. The Helicopter Cabin has one too, in the middle of its roof (where four cells meet), for the **Main Rotor**: one big rotor that tilts to keep the helicopter level. Remove it with a right click like any part, and if you take the hull away the screw falls off with it.

**Tail rotors:** turn an **Air Propeller** sideways (R) and put it on the end of a Tail Boom, far from the middle. When you steer with **A** and **D**, the flight computer pushes it left or right to spin the vehicle round, at a steady speed, and W doesn't push it. You don't have to tell it that it's a tail rotor: it works out which propellers can turn you from **where they are and which way they point**. One far out on a boom turns you easily, so it does the work. One right in the middle of the vehicle can't turn it at all (it would only shove it sideways), so it's left alone. (Wire one to a button and it's yours instead: it pushes while you hold the button.) Try it on the Buggy!

**Winch and Grappling Hook:** a rope with a hook on the end. You can tell the three winches apart by colour and by what hangs on the front: the **grey** Winch has a crane hook, the **red** Grappling Hook has a launcher tube and a three-pronged hook, and the **yellow** Claw Winch has a claw. Wire one to a button (like a spring), then in the test map:
- **Tap** the button to let the hook out. The **Winch** lowers it straight down, like a crane. The **Grappling Hook** shoots it forwards.
- The hook holds on to whatever it touches: crates and other loose things. The Grappling Hook also sticks to the ground and walls.
- **Hold** the button to reel in. That lifts what's on the hook, or pulls your vehicle towards it.
- **Tap** again to let go, and tap once more to bring the hook home.
- A winch can only pull so hard. If something is too heavy, it just won't come up. Try a bigger vehicle, or two winches!

**Claw Winch:** a winch with a **claw** on the end of a long rope (30 m: down a cliff, or to the bottom of the Harbor). It works like the Winch: tap to lower the claw, hold to lift, tap to drop, tap again to bring it home. The claw grabs whatever it lands on and holds it **by its middle**, so it hangs level and doesn't swing round to hang from a corner. It holds anything loose: crates, treasure chests, shipping containers, even another car. Load the **Claw Truck** starter to try it: it has the Claw Winch on a tall arm over its nose (button 1), and a counterweight at the back (two extra motors and a row of blocks) so a heavy load doesn't tip it onto its nose. Take the counterweight off and try carrying a chest over a bump: the nose sinks and scrapes. Where the weight sits matters!

**Grabber:** fit the grey claw to your vehicle and wire it to 1, 2 or 3. Drive its open jaws up to a loose prop, then tap the button to hold it. Tap again to let go. You can use it anywhere, without a mission. It holds anything that fits between its jaws, however heavy: crates, barrels, hay bales, a big battery. Something too wide for the jaws (a shipping container) makes them shudder and slip open. Heavy loads still weigh down your vehicle, so a small vehicle can tip. R, changing vehicles with Tab on the test map, and rebuilding the vehicle after a Detacher fires all let go of the load. On the island, swapping vehicles or going to the garage doesn't: the parked vehicle keeps holding it.

The jaws grab the nearest prop that is light enough. A prop that is too heavy is skipped, so a lighter one in the jaws still gets picked up; the jaws only shudder and slip open if everything in them is too heavy. The limit checks the grabbed prop's own mass; things resting on it are separate bodies, so their weight is not included in that check. Their contacts still affect the vehicle's balance.

![The grabber's open jaws](images/grabber_open.png)
![The grabber holding a crate](images/grabber_closed.png)

**Bike Wheel and the Motorbike:** the Bike Wheel is a thin wheel with spokes. Put two wheels **in a line, one behind the other**, with a Seat and a Motor, and you've built a bike. Nothing holds a bike up sideways, so the rider in the seat balances it: standing still it stays upright, and in a turn it **leans into the corner** like a real motorbike. Lie it right down and the rider gives up: press **R**. Load the **Motorbike** starter to try it. It's light, so it's fast, and it flies off ramps. (Any wheels in a line count, even ordinary Wheels.)

**Farm wheels and machines**

The garage has three tyre sizes. They always point forward; use mirror mode to fit a matching pair on the other side.

| Part | Grid space | Radius | Use |
| --- | --- | --- | --- |
| Wheel | 1 × 1 × 1 | 0.45 m | Light buggies and steering wheels |
| Big Wheel | 1 × 2 × 2 | 0.95 m | Deep chevron tread for tractors and cranes |
| Huge Wheel | 2 × 3 × 3 | 1.4 m | Wide block tread for dumpers and heavy builds |

The axle sits in the middle of the wheel's grid space. Leave the whole space clear when building. Big tyres reach over curbs and bumps, and have more grip; they weigh more too. They use the same motor force and gearing as small wheels. Each wheel tunes its suspension for its own travel, so mixing front and rear sizes works.

Load **Farm Tractor** for big rear tyres, small steering wheels, a yellow cab with its own strong motor and battery, and a tow hitch. It's heavy (about a tonne), and much of that is its iron bonnet at the front, so it doesn't tip back or lose its steering when it pulls. On the back of the cab, in the middle, is a **Grappling Hook** (button 2): drive up with your back to a shipping container, tap 2 to shoot the hook into it, then drive away. The tractor drags even the bottom container out of a stack of three, and it can haul one up the Scrapyard ramp and down into the river. Tap 2 again to let go. The cab has a diff lock: when the light front tyres can't grip, their push goes to the big rear tyres, so they do the pulling. Wire a **Tow Hitch** to a button and press to detach anything attached through it, just like a Detacher. The starter's hitch is on button 1.

Load **Dumper** for four huge tyres and a tipping tray: hold 1 to lift the tray, release to lower it. The **Crane** now rides on Big Wheels too.

![Farm Tractor in the garage](images/garage_tractor.png)
![Farm Tractor on the island](images/farm_tractor.png)
![Dumper on huge tyres](images/garage_dumper.png)

**Ballast:** press a button to make something sink, press it again to make it float.
- Wire a **Submarine Hull** to a button. Press it and water flows into its ballast tanks: the sub gets heavy and dives. Press it again and the water is blown out, so it floats back up. Filling and emptying take a couple of seconds.
- The **Ballast Tank** (a blue tank with grey bands) does the same for anything else. Empty, it's a big float. Full of water, it holds nothing up. Put a few on a boat to make it sink and rise.
- The Submarine Hull works fine without a button too: it just floats.

**Hinge:** the orange pin along its top is what things swing round. Everything joined through a hinge is a separate piece that can swing instead of being stuck: a tipper tray, a drop-down ramp, a drawbridge.
- The hinge joins things on its **front, top, bottom and sides** (its box fills the front half of its cell). Nothing can glue on behind it.
- Build a tipper: two hinges on the back of a buggy (their pins pointing left-right), plates on top of them for a tray, walls round it. Then crates in the tray.
- **Wire the hinges to a button and hold it:** the tray swings up (the motors use battery). Let go and it comes back down on its own.
- Not wired: the hinge swings freely, and it stops where you built it and where its limit is. Turn a hinge with **R**/**T**/**Y** to point its pin a different way.

**Detacher:** glue until you press its button. Everything joined through it lets go at once: drop a trailer, tip cargo off the back, let a rocket stage fall away. The detacher itself pops loose too, so you can see where it came apart. Like a spring, it does nothing until you wire it to a button.

**Save** (the box with a green arrow going in) keeps your vehicle under the name in the box next to it. **Load** (the box with a yellow arrow coming out) shows photos of all your vehicles; starters have a star. Click one to build it, or click outside the box to close it. When there are more than three rows, scroll with the mouse wheel or the bar on the right (on a gamepad, move the cursor to the top or bottom of the photos). Your own saved vehicles have a small **red bin** in the corner: click it, and the garage shows the vehicle crossed out with a **red bin** (delete it, for good) and a **red cross** (keep it). Starters can't be deleted. Deleting the vehicle you're building keeps it in the garage; save again to keep it. Saved vehicles also show up when you press Tab in the test map.

If saving would **replace a different vehicle** with the same name (say you loaded "My Car", pressed the broom and built something new), the garage asks first. It shows the saved one crossed out, an arrow, and your new one, with three buttons: the **red save** button replaces it, the **green save** button keeps both (the new one gets a number: "My Car 2"), and the **red cross** doesn't save. Saving the same vehicle again after changing it never asks. Undo after the broom remembers where it came from.

## Missions

The **crate and flag** buttons on the right of the garage start a challenge with the vehicle you've built (hover to see its name). Your best time and medal show on the button.

**Special Delivery:** get the orange crate into the green zone on the far side of the pond.
- The clock starts when you first press the throttle.
- Medals: **gold** under 0:15, **silver** under 0:25, **bronze** under 1:00.
- **T** restarts the mission, and **G** takes you back to the garage to improve your design.

Tips (spoilers!):
- A flat front pushes the crate fine in a straight line, but it slides off as soon as you turn. Build "forks" (blocks sticking forward on both sides) so the crate sits between them.
- The crate floats. Going straight across the pond is shorter, but your vehicle has to swim and climb out too.
- Carrying the crate in a tray is another way to do it (see Thin parts). Working out how to get the crate *into* the tray is up to you!

To make your own delivery mission, duplicate `missions/special_delivery.tscn`, then move its **Start**, **Cargo** and **Goal** nodes in the editor and set the medal times in the Inspector. Add it to the `MISSIONS` list in `game.gd`.

## Driving controls

| Action | Keyboard | Gamepad |
|---|---|---|
| Drive / reverse | W / S (or the up / down arrows, or 8 / 2 on the number pad) | Right trigger / left trigger (or left stick up / down) |
| Steer | A / D (or the left / right arrows, or 4 / 6 on the number pad) | Left stick |
| Brake | Space | Left bumper |
| Flip upright | R | Y |
| Next vehicle | Tab | Back / View |
| Back to the garage | G | Start / Menu |
| Restart mission | T | D-pad down |
| Accessory buttons | 1 / 2 / 3 | A / X / B |
| Swing the camera round | Q / E | Right stick left / right |
| Camera higher / lower | Shift + W / S | Right stick up / down |
| Camera back behind | C | Press the right stick in |

The camera stays where you put it, even when you press Tab, until you press C.

**Flying a helicopter or a drone** (once it's hovering, the keys at the bottom change to show this):

| Action | Keyboard | Gamepad |
|---|---|---|
| Up / down | W / S (a drone with its rotors on a button: hold the button to go up) | Right trigger / left trigger |
| Turn round | A / D | Left stick left / right |
| Fly forwards / back | Up / down arrows (number pad 8 / 2) | Left stick up / down |
| Fly left / right | Left / right arrows (number pad 4 / 6) | D-pad left / right |

It leans the way it's flying, like a real one, and when you let go of the arrows it leans back to stop and hovers in one place. The faster it's flying forwards, the slower A/D turn it, so it swings round in a smooth curve instead of sliding sideways.

On a helicopter the tail rotor is always pushing a little: the big rotor twists the helicopter the other way, and the tail rotor stops it spinning round. Turning harder makes it push harder.

**Flying a plane.** Once a plane is off the ground and going fast enough for its curved wings to hold it up, the seat's flight computer flies it with its **wings**. It moves them a little, like a real plane's flaps: the ones far out to the sides roll it, the tail points the nose up and down, and a wing on its edge (the fin) keeps the nose pointing into the wind. You don't have to say which wing is which: it works that out from where they are. The keys at the bottom change to show this:

| Action | Keyboard | Gamepad |
|---|---|---|
| Faster / slower | W / S | Right trigger / left trigger |
| Bank and turn | A / D (or the left / right arrows) | Left stick left / right |
| Nose down / nose up | Up / down arrows (like a pilot's stick: push forwards to go down) | Left stick up / down |

After take-off it climbs about 12 m and then **holds its height**. Let go of the arrows and it holds the height it's at; let go of A/D and it levels its wings. If it gets too slow it won't climb: it lowers its nose to speed up. On the ground, the propellers still steer it like before.

## Things to try

- Hit the **jump ramp** straight ahead, then smash the **crate pyramid** behind it.
- Drive the **Buggy** into the **pond** (to the right). It floats, but it's stuck, because wheels can't swim.
- Press **Tab** for the **Amphibian**. Its floats and propellers get it across the pond and up the ramp on the far side.
- Press **Tab** again for the **Plane**. Point it down a long, clear stretch (the east side of the map is best) and hold **W**. It takes off by itself at about 55 km/h, climbs a little and then flies level. Hold **A** or **D** to bank into a turn, and use the **up/down arrows** to dive and climb.
- Put **Flat Wings** on the sides of the Buggy, and a couple at the back as a tail, then hit the jump ramp. You glide much further.
- Press **Tab** again for the **Hopper**. Press 1 to jump, and 2 to kick a crate.
- Press **Tab** for the **Submarine**: one Submarine Hull with a Ducted Screw on its tail socket. Backing up with **S** steers like a car reversing: hold **A** and the nose swings right. It starts in the corner of the pond, because water propellers can't push on land. Press **1** to dive, and **1** again to come back up.
- Press **Tab** for the **Crane**. Drive up so the hook hangs over a crate, tap **1** to let the hook down onto it, hold **1** to lift, then drive off with it. Tap **1** to drop it.
- Press **Tab** for the **Grapple Buggy**. Tap **1** to shoot the hook, then hold **1** to pull yourself along. Try hooking a crate and dragging it, or hooking the wall.
- Press **Tab** for the **Claw Truck**. Park with the claw over a crate, tap **1** to lower the claw, hold **1** to lift, drive off, and tap **1** to drop it.
- Press **Tab** for the **Helicopter**: one big Main Rotor on its roof and a tail rotor. Hold **W** to go up, and let go to **hover**: the seat's flight computer keeps it steady by tilting the rotor a little, like a real helicopter (it hangs slightly tilted, so the rotor is right above its weight). **A/D** spin it round with the tail rotor. Hold **S** to come back down.
- Press **Tab** for the **Motorbike**: two thin Bike Wheels in a line. Hold **A** while going fast and watch it lean into the turn.
- Press **Tab** for the **Tipper**. Park it next to the crate pyramid, put a crate in its tray, then **hold 1**: the tray swings up and dumps the crate out the back. Let go and the tray comes back down. Try building your own with hinges — or a trailer on a **Detacher** that lets go when you press its button.

## The island

The **blue button with an island on it** (next to the green Test Drive button in the garage) takes your build to the **island**: a big open world, about 1.3 km across, with a little seaside town: a ring road round the Garage (the big building with the red roof and the striped chimney), houses, a row of shops on the road down to the beach, beach huts, street lamps, harbour sheds, a lighthouse, a farm barn, a crane and shipping containers on the dock, and lots of trees, palms and bushes. Roads lead to the Harbor, the Farm, the bridge, the Scrapyard and up the mountain.

You start by the Garage, facing south, with the beach straight ahead. Boats and the Submarine start in the sea just off that beach. R works like on the test map.

**More than one vehicle.** On the island, your vehicles stay where you leave them. Press **G** to go to the garage, and build or load another vehicle. Press the island button and you're back on the **same island**: everything is where you left it, your first vehicle too, and the new one is parked next to the start. Press **Tab** to swap between your vehicles (**Shift+Tab** goes the other way). The ones you're not driving keep their brakes on, and a hovering helicopter keeps hovering, still holding whatever it carries. So you can lift a crate with the Helicopter, fetch a flatbed truck from the garage, drive it underneath, swap back to the Helicopter, put the crate down, then swap to the truck and drive it away. A charging mat fills any vehicle parked on it, even one you're not driving. You can have up to 8 out; bringing out a 9th sends the oldest back. The test map, or a mission, starts fresh every time.

| Place | Where | Try |
|---|---|---|
| **South beach** | straight ahead from the start | Drive into the sea, or drive a boat out of it |
| **The Basin** | the deep sea to the south-east, with small islands | Dive the Submarine (it's 28 m deep). Land on the big flat island. |
| **The Harbor** | south-west: a bay with a stone dock, a wooden jetty and a boat ramp | Sail in through the gap, or drive down the ramp into the bay. Fish the sunken treasure chests out (see the jobs below) |
| **The river** | from the Peaks, down a waterfall, past the Garage to the Basin | Cross it on the wooden bridge north-east of the start |
| **The Scrapyard** | east: a sunken quarry with steps round its sides, and stacks of shipping containers | Drive down one of the three dirt ramps. Push the containers over, tow one with the Grapple Buggy, lift one with the Crane, or knock one into the sea (they float) |
| **The Peaks** | north-east mountains with snow on top | Find the brown switchback road up to the flat shelf (a future airstrip) |
| **The Farm** | north-west: a red barn and silos, fields of wheat, corn and cabbages, a big flat Build Field, a pond with a dirt track round it, and a brook with a wooden bridge | The three Farm jobs below. Push the hay bales, barrels and tyres about, or build something on the flat field |

The edges of the world are cliffs (too steep to drive up) or invisible walls out at sea.

### Jobs round the island

Some places have a **job** waiting: a white bubble floats over it with a picture of what it wants. There's no timer and no score, and you don't have to start anything. Do them in any order, in as many trips as you like, with whatever you've built. When one's done, its **green flag goes up**, confetti flies and the bubble pops. (A trip to the garage doesn't undo it.)

| Bubble | Job | Ideas |
|---|---|---|
| a hay bale | Get **three hay bales into the pen** in front of the barn. The bales are lying near the corn and wheat fields. The dots under the bubble fill up as bales arrive | They're round, so they roll when you push them. A wide pusher or forks help |
| a red and white ball | Push the **giant ball into the goal** at the west end of the Build Field | It's light and bouncy. Line up behind it before you push |
| a chequered flag | Drive **through every gate round the pond**, starting at the chequered one by the road | The next gate's light glows yellow, with a yellow arrow over it. Gates you've done turn green |
| a treasure chest | **Fishing at the Harbor:** three treasure chests fell off the dock and sank. Get them all into the **pen on the dock**, behind the yellow crane | You can see them under the water, just off the dock's edge. Park the **Claw Truck** at the edge with its claw over one, tap **1** to lower the claw, hold **1** to lift it out, back up, find a way round the crane to the pen, and tap **1** to drop it in. The chests are heavy and they sink, so pushing them won't work |
| a big battery | **The lighthouse is out:** its new battery fell off the supply boat and sank in the shallow water north of the lighthouse rock. Get it up to the **lighthouse door**, and the lamp lights up and shines round | The battery is heavy and sinks, and the lighthouse is on top of steep rocks. Fish it up with a Submarine or a Claw Winch, then lift it, carry it or tow it up. Several vehicles working together can help |

Lots of other things lie about to play with: barrels and tyres by the track, crates, pallets, milk churns and a big battery by the barn, and planks and a steel girder by the brook (make a ramp, or bridge a gap). Wooden things and barrels float. The big battery and the girder sink. To see them all side by side, on land and in water, open `showcase/props.tscn` and press **F6**.

### Charging mats

Battery getting low? Keep an eye out for a **charging mat**: a big, flat, dark square on the ground with a thin yellow edge. There's no sign pointing to them: you have to find them. **Drive onto one and stop.** Rolling through doesn't count: you have to park. The mats are big, so even large builds fit.

While you're parked, the mat's edge glows, a few sparkles drift up, and a **battery picture** pops up over you and fills bar by bar. When it **blinks green** you're full. Drive off whenever you like, with whatever charge you've got. It's free and there's no timer.

There are five of them on the island. Here's where, if you'd rather not hunt for them yourself: next to where you start by the **Garage**; at the **Farm**, between the barn and the dirt track; on the **Harbor** dock; at the top of the **Scrapyard**'s west ramp; and up on the **airstrip** at the top of the mountain road.

Every vehicle fills its small battery under the seat (120) in about 4 seconds. Battery parts make the battery bigger, so filling it takes longer. Boats with only water propellers can't reach a mat yet.

### Change the island

The island's shape is a **picture**: `world/island/heightmap.png`. It's 512 × 512 pixels and grey: **black is low, white is high**, and a grey of about 64 (out of 255) is sea level. Open it in any paint program (Paint, GIMP, Krita, even an online one), paint, save it as a PNG, and run the game again:

- **Paint lighter** to make a hill. Lighter still for a mountain.
- **Paint darker than sea level** to dig the sea in, a new lake bed, or a deep hole for the Submarine.
- **Soft brushes** make gentle slopes you can drive up. A **hard edge** makes a cliff.
- The top of the picture is north. The middle of the picture is the middle of the world.

The numbers are in `data/island.json`:

- `metres_per_pixel` (2.5) sets how big the island is. Try 4 for a much bigger island.
- `lowest` and `highest` are the heights of black and white.
- `colors` sets the ground's colour by height (sand, grass, hills, rock, snow), and `patches` paint some places a different colour (the Scrapyard's dirt, the mountain road).
- `waters` lists the flat rectangles of water: the sea, the pieces of the river (each piece is flat, so the river steps down in little waterfalls) and the Farm pond. Each one has a middle (`center`), a `size`, a height (`level`) and a turn (`yaw`). If you paint a new lake, add a rectangle here at the right height, or it stays dry.

### Change the town

The town is in `data/town.json`. Every building is one line: its `type`, where it goes (`center`, as `[x, z]` in metres), how big it is (`size`: width, depth, height), which spot its front door looks at (`face`), and its colours (`wall` and `roof`). Copy a line, change the numbers, and you have a new house. It sits on the ground by itself, and its windows, door and roof sort themselves out.

The types are **templates** in `data/buildings.json`: `house`, `cottage`, `shop`, `workshop` (the Garage), `shed`, `barn`, `hut`, `tower`, `lighthouse`, `crane` and `containers`. A template says which pieces a building is made of: plank or metal walls, the roof's shape, what kind of door, a chimney, solar panels, a sign with a picture on it.

- **Change one building:** add a template's word to its line, like `"roof_type": "hip"`, `"chimney": true` or `"emblem": "anchor"`.
- **Make a new kind of building:** add a template to `data/buildings.json` (start from another one with `"extends": "house"`).
- **Loose containers:** `"loose": true` on a `containers` line makes them things you can push, tow and lift, like the Scrapyard's. How heavy they are and how well they float are `mass` and `buoyancy` in the `containers` template.
- **Charging mats:** a `charger` line is a charging mat. Copy one and move its `center` (pick flat ground). How big it is (`size`, metres), its colours, how fast it charges (`rate`, charge per second) and how slowly you must be going to count as parked (`max_speed`, metres per second) are in the `charger` template in `data/buildings.json`. Put one of those words on a mat's line to change just that one.
- **Bridges:** a `bridge` line is a wooden bridge: `size` is its width and length, `face` is where it leads, and `ground` is the height of its deck (the height of the banks).
- **Slow graphics card?** The town is cut into square tiles (`tile_size`, metres) so the computer only draws the ones you can see. Bushes and crops have no shadow and vanish past `detail_distance` metres: make it smaller if the island stutters, bigger if you miss them.

The Farm is in `data/town.json` too:

- **Dirt tracks** are roads with `"dirt": true`.
- **Fields** (`fields`): where they go, how big, which `crop` (`wheat`, `corn` or `cabbage`, see `crops` in `data/nature.json`), and which side the fence's `gate` is on.
- **Loose things** (`props`): a `type` from `data/props.json` and where it lies (`at`). `count` puts a row of them, `stack` piles them up. Each kind's weight, size, how well it floats (`buoyancy`: more than its `mass` and it floats), grip (`friction`) and bounce are in `data/props.json`.
- **Jobs** are in `data/tasks.json`: what to bring (`prop`), how many (`need`) and where (`zone`), or the race `gates`. Move a gate or the pen, or make a new job by copying one.

To see every kind of building and tree side by side, open `showcase/buildings.tscn` and press **F6**. `docs/design-language.md` explains all the pieces.

Roads are lists of points; the ring road is a `loop` with a middle and a radius. `trees` sets how many trees and palms there are (change `seed` to scatter them differently), and `no_trees` keeps some places open. What the trees, palms, bushes and rocks look like (and how many bushes and rocks) is in `data/nature.json`.

The dock, the jetty and the bridge are boxes in `world/island.tscn`. Move them in the editor like on the test map.

`tools/make_island_eroded.py` is how the picture was made (in Python): it starts from the shapes in `tools/make_island.py` (the first, smoother island), then lets pretend rain wear valleys and ridges into it, and lays the winding river and its water pieces. You don't need it to change the island, and running it again paints over your picture and the river lines in `data/island.json`. Try `--seed 2` for different mountains.

## Make a vehicle by hand (the JSON way)

The garage is the easy way, but vehicles are just **blueprints**: JSON files in `data/blueprints/`. Each part has a grid position `[x, y, z]`:

- **x** is left (−) / right (+).
- **y** is down (−) / up (+).
- **z** is forward (−) / back (+). Forward is *minus* z.
- Each grid cell is 1 metre.

To make one:

1. Copy `buggy.json` to `my_car.json` and change the `"name"`.
2. Add, move or remove parts. The part types are listed in `data/parts.json`.
   - `"rot"` turns a part: 0 to 3 turn it round in quarter turns, 4 points it down, and 5 points it up. Add 6, 12 or 18 to also roll it a quarter, half or three-quarter turn (a Flat Wing with rot 6 is a rudder). The garage's turn, tip and roll buttons set this for you.
   - `"button": 1` wires a part to accessory button 1 (or 2 or 3).
3. Everything in `data/blueprints/` appears in the garage's **Load** pictures and in the test map's Tab list.

Rules the physics enforces:

- You need a **seat** and an **electric motor**, or nothing pushes the vehicle.
- Wheels in front of the middle of the vehicle steer.
- Heavy parts high up make the vehicle tippy.
- Electric motors make **power**, and every wheel on the ground and every propeller shares it. More propellers on one motor won't make you much faster: add another motor instead (but motors are heavy). The garage shows **power per kg** as the orange bar under the speedometer; longer means faster.
- There are two propellers. The blue **Water Propeller** only pushes in water. The white **Air Propeller**, with long blades, pushes in the air but only weakly under water.
- Propellers push from where they are, so one off to the side will turn you.
- Propellers swivel when you steer, like an outboard motor. That's how you steer in water. A propeller pointing sideways doesn't push you along, so W leaves it alone; steering uses it if it's far enough from the middle to turn you (see **Tail rotors**).
- Wheels only grip the ground. They can't climb on crates, so push things with your body or forks.
- Motors run on **battery** charge, and use it for the power they actually deliver: flat out on the road uses the most, while wheels spinning in the air or a water propeller on dry land use nothing. Every vehicle has a small battery under the seat: 2 minutes of full throttle with one motor. Each **Battery** part adds 1 more minute but weighs 40 kg, and every extra motor uses charge too. When the battery goes flat, the wheels and propellers stop pushing. It's fully charged again when you respawn (Tab), restart a mission (T), or go back to the garage (G). On the island you can also park on a **charging mat** (see the island section). The green bar under the battery in the garage shows how long it lasts (hover for seconds), and the driving screen shows a battery gauge if you have Battery parts.
- Wings lift when air flows over them, and the faster you go, the more they lift. They push from where they are, just like propellers.
- **Wing** (cream) is curved: it lifts even when it's level, so it's the one that gets a plane off the ground. But on a car it makes the tyres light and slippy.
- **Flat Wing** (pale blue) only lifts when it's tilted into the wind. Use it as a **tail**: a few flat wings well behind the middle keep the nose pointing where you're going, like the feathers on a dart. Without a tail, a plane or a glider tips its nose up and flops.
- Tilt the wing too steeply (more than about 15°) and it **stalls**: most of the lift suddenly goes away.
- Wings do nothing under water.

## Make a new part (still no code)

Open `data/parts.json` and copy an entry. The numbers you can change:

- `mounts` (on a body part): its sockets. Each has a `name`, where it is (`at`: metres in the body's model, which is centred on its footprint with its bottom at 0), how the part on it is turned (`rot`) and which parts fit (`accepts`). `mount_only: true` on a part means it only goes on a socket.

- `description`: the sentence on the part's card when you hover its photo in the garage.
- `strength`: how strong its joints to its neighbours are (20000 if you leave it out). Nothing breaks yet; this is for damage later.
- `mass`: weight in kg.
- `buoyancy`: kg of weight the part can hold up under water. A part floats if this is more than its mass.
- `engine.power` and `engine.force`: power is how fast it can keep pushing (more power = higher top speed). Force is the most push it gives when you're standing still.
- `engine.battery_use`: how much charge the electric motor uses per second at full power (less when it isn't working flat out). `battery.capacity` is how much a Battery part holds. `seat.reserve_battery` is the small battery every vehicle gets; Battery parts add to it.
- `wheel.radius`, `wheel.travel` (suspension) and `wheel.grip`.
- `thrust.force`, `thrust.steer`, `thrust.air`, `thrust.water` and `thrust.blade`: the most a propeller can push (it also needs motor power), how many degrees it swivels when you steer, how much of its push it keeps out of the water and under water (1 = all, 0 = none), and how long its blades look.
- `shape`: makes a part thinner than a whole cell. It's a list of boxes, each with a `size` `[x, y, z]` in metres and an `offset` from the middle of the cell. For example, `{"size": [1, 0.2, 1], "offset": [0, -0.4, 0]}` is a plate lying on the bottom of the cell. The boxes are what you see, what things bump into, and where the part's weight is. Look at the Plate, Wall and Tray to see how it works.
- `thin: true`: the part sticks onto one side of its cell (the side its shape leans towards) instead of filling it, so a normal part can share the cell. Plate, Wall and Tray have it.
- `footprint`: makes a part bigger than one cell, e.g. `[1, 1, 3]` is three cells long. It starts at the cell you click and goes right, up and back (R turns it). Without a `shape`, the part is one box that fills its footprint. Big parts float like lots of little blocks, so a wide hull rights itself when it tips.
- `density` on a `shape` box: makes that box heavier for its size than the part's other boxes. The Submarine Hull's keel has `"density": 30`, so its weight sits low and it doesn't roll over in turns. (Water still lifts by size.)
- `wing.area`, `wing.lift`, `wing.stall` and `wing.camber`: how big the wing is in square metres, how strongly it lifts, the angle in degrees where it stalls, and how much it lifts when perfectly level.
- `ballast.flooded_buoyancy` and `ballast.fill_time`: how many kg the part still holds up when it's full of water (instead of its `buoyancy`), and how many seconds it takes to fill or empty.
- `spring.impulse`, `spring.kick_speed`, `spring.reach` and `spring.cooldown`: how hard a spring kicks, the fastest it can fling a crate, how far its foot stretches, and how long it takes to reload.

Try a monster-grip wheel, or a float that makes things fly out of the water.

## Change the map

To change the island, see **Change the island** above. For the test map, open `world/test_map.tscn`. The ground, ramps and pond are **CSG** boxes and spheres. Select one, then drag it, resize it, or duplicate it (Ctrl+D). Anything under the `Ground` node is merged into one solid floor, and setting a box's *Operation* to **Subtraction** digs a hole. To move the pond, move the `PondPit` box and the `Pond` water node together.

## The design kit

How things should look (rounded edges, bolts where parts join, colour says the job) is written down in `docs/design-language.md`. Open `showcase/buildings.tscn` and press **F6** to see every building and tree. Open `showcase/showcase.tscn` and press **F6** to see the Bodgeworks look for vehicles: every kit part (blocks, beams, wheels, wings, propellers and more) and five starter platforms (a rover, a submarine, a plane, a helicopter and a boat). Right-drag or use the arrow keys to look round, scroll to zoom, and press **Space** to jump to the next one. The propellers spin.

The platforms are just for looking at. But their bodies (the submarine hull, the plane body, the helicopter cabin and the tail boom) are real parts in the garage: see **Body parts** above.

## Where things live

```
project.godot          Godot project settings (uses Jolt physics)
data/parts.json        the part catalog: every part's numbers
data/blueprints/       vehicles, as lists of parts on a grid
vehicle/vehicle.gd     a vehicle: puts the pieces below together, and holds your controls and the battery
vehicle/vehicle_graph.gd      the vehicle's parts and which ones are stuck together
vehicle/assembly_compiler.gd  turns those parts into a physics body (weight, balance, colliders)
vehicle/force_model.gd        every tick: wheel, float, propeller and wing forces
vehicle/accessories.gd        what buttons 1/2/3 do: springs, winches, ballast tanks
vehicle/part_catalog.gd  loads and saves the JSON files
vehicle/part_visuals.gd  what each part looks like (shared by the garage and the test map)
garage/                the garage editor (garage.gd), its orbit camera, the picture icons
                       (ui_icon.gd), part/vehicle photos for buttons (thumbnails.gd), and the
                       helpers drawn on your build: red ball, arrows, outline (build_overlay.gd)
game.gd                global state: your build, the mission list, and the save file (best times)
missions/              delivery missions, the crate and its floating
world/test_map.tscn    the test level
world/island.tscn      the island (open world); its ground is world/island/heightmap.png,
                       its numbers are in data/island.json, built by world/terrain.gd;
                       its town is data/town.json, built by world/town.gd from the building
                       kit (world/building_kit.gd, data/buildings.json) and the nature kit
                       (world/nature_kit.gd, data/nature.json)
tools/make_island*.py  made the island's heightmap and river (you don't need them to repaint it)
world/main.gd          spawns the vehicle and reads your controls
world/input_setup.gd   the key and gamepad bindings
world/water.gd         the pond (anything inside it gets buoyancy)
camera/chase_camera.gd the follow camera
kit/                   the design kit: the concept-art look, built in code (parts and vehicle platforms);
                       kit/baker.gd is the shape toolbox everything is built with
showcase/              scenes that show off the design kit (showcase.tscn), every building and tree (buildings.tscn)
                       and every loose thing (props.tscn)
world/prop_kit.gd      what the loose things look like (data/props.json); world/loose_prop.gd makes them push and float
world/world_task.gd    the Farm's jobs (data/tasks.json): bubbles, pens, goals, race gates, flags
world/charger.gd       charging mats: park on one and your battery fills (edge glow, sparkles, battery bubble)
tests/                 automated checks that run without a screen
docs/spec/             the design spec and architecture (a starting point, not gospel)
```

## Automated tests (optional)

Run them all with one command. It prints PASS or FAIL for each test, and exits with an error if anything failed:

```
GODOT=/path/to/godot tests/run_all.sh
```

It takes about a minute, because the driving tests run at the same time. The garage test needs a window, so on a computer without a screen it runs under `xvfb-run` (and is skipped if that isn't installed). Each test's full log is saved; the script prints where.

You can also run one test on its own. This drives the car without opening a window, prints what happens, then checks it (for example, `straight` must cover at least 60 m without tipping over):

```
godot --headless --path . --script res://tests/drive_test.gd -- buggy straight
godot --headless --path . --script res://tests/drive_test.gd -- amphibian ramp
```

The scenarios are `straight`, `turn`, `pond`, `ramp`, `push` (weave while pushing a crate), `pyramid` (plough through the crates), `swim` (steer in the pond), `power` (6 propellers on one motor mustn't be much faster than 2), `airprop` (air vs water propeller on land), `battery` (go flat, or keep going with a Battery part), `jump` (off the jump ramp; with a winged vehicle, the plain buggy jumps first to compare), `fly` (full throttle down the long east side: it takes off and then levels off), `hop` (press 1 and the spring must lift it over 0.5 m), `kick` (press 2 and the spring must kick a crate over 3 m), `hover` (`drone_wd`: W climbs, letting go hovers, A turns), `drone` (hold 1 to climb, W flies forwards, let go to come down) , `hold` (`button_sled`: a propeller on button 1 ignores W and runs while 1 is held), `tail` (a tail rotor turns it standing still, and W alone doesn't spin it), `tailbutton` (a wired sideways propeller pushes while 1 is held), `middle` (a sideways propeller over the middle stays idle when you steer), `lift` (the helicopter's rotor takes it up, it hovers and turns), `move` (the arrows fly a hovering helicopter forwards and right, and it stops when you let go), `steady` (the helicopter's tail rotor keeps pushing through a turn, and turning while flying forwards doesn't skid), `bank` (the plane banks into a smooth turn and levels its wings after), `climb` (the plane's arrows climb and dive, and it holds its height), `arrows` (the Buggy driven with the arrow keys only), `reverse` (the submarine backs up while steering: it keeps going backwards and turns like a car) `launch` (a boat with only water propellers starts in the pond and sails off; the buggy still starts on land), `flip` (turned upside down, R puts it back on its wheels; with the `tipper`, the tray comes too) and `dive` (press 1: the submarine floods its tanks and goes right under; press 1 again: it comes back up). Use `forklift`, `buggy_battery`, `winged_buggy`, `plane`, `hopper`, `drone`, `drone_wd`, `button_sled`, `plate_deck`, `submarine`, `helicopter`, `tail_rotor_buggy` or `tail_rotor_wired`, `middle_prop_buggy` instead of `buggy` to try another vehicle, or give a blueprint's path, like `res://data/blueprints/plane.json`. The checks are at the bottom of `tests/drive_test.gd`, in `_check_expectations()`.

The island test drives each starter vehicle on the island. `reach` drives from the start to the beach, `swim` then swims out to sea, `move` checks it gets moving (for ones that fly or sail), `dive` sends the Submarine down in the deep Basin, and `climb` drives the Buggy up the mountain road. At the Farm, `farm` checks the jobs and loose things are there and settle, `hay` puts three bales in the pen and checks the flag goes up (and stays up after a garage trip), `ball` has a robot driver push the giant ball into the goal, and `race` has it drive round the gates. `charge` parks on the Garage charging mat with an almost flat battery and checks it fills up, that reversing off stops it, and that driving straight across the pad doesn't charge. `tests/props_test.gd` checks which loose things float and which sink. (If you've repainted the island, run `godot --headless --path . --import` first, so the tests see your new picture.)

```
godot --headless --path . --script res://tests/island_test.gd -- buggy reach
godot --headless --path . --script res://tests/island_test.gd -- submarine dive
```

An autopilot can play the delivery mission and report the time. It fails if it doesn't finish, or is slower than silver:

```
godot --headless --path . --script res://tests/mission_test.gd -- res://tests/blueprints/forklift.json
```

Add `carry` to start with the crate already sitting in the vehicle's trays. Then the test also fails if the crate falls out before the finish:

```
godot --headless --path . --script res://tests/mission_test.gd -- res://tests/blueprints/carrier.json carry
```

The grid test checks the building rules directly (which parts touch, what can share a cell, what falls off) and that every starter vehicle is in one piece. It takes under a second and needs no window:

```
godot --headless --path . --script res://tests/grid_test.gd
```

The garage test clicks around like a player would, so it needs a window:

```
godot --path . --script res://tests/garage_test.gd
```

To take screenshots of the garage, the test map, the pond and the mission (they go in the `shots` folder):

```
godot --path . --resolution 1280x720 --script res://tests/screenshot.gd -- all shots
```

The camera spots are in `tests/screenshot_presets.json`. Add your own there.

### On GitHub

Every pull request, and every push to `main`, runs `tests/run_all.sh` on GitHub with Godot 4.7.2 (see `.github/workflows/tests.yml`). A green tick on the PR means everything passed. If it goes red, open the **Tests** check to read the log. Logs and screenshots from the failed run are attached at the bottom of the run's summary page under **Artifacts**.
