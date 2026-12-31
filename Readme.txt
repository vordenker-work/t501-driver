T501 Tablet 1.1 — Apple silicon, macOS 27
(i have only tested on 14" macbook pro)
For the SZ PING-IT T501 (USB 08f2:6811). Independent, locally signed build.

1. Quit any running T501 driver from the menu bar. Drag T501 Tablet to
   Applications, replace the previous version and open the installed app.
2. Use the buttons in the window to enable T501 Tablet under System Settings >
   Privacy & Security > Input Monitoring (read tablet reports) and Accessibility
   (send pointer and shortcut events). If prompted, quit and reopen the app.
   A greyed-out permission button means access is already available.
3. Choose a display. Hover the pen, then press lightly and firmly. The pressure
   meter shows the raw input, from 0 to 2047. To check application support,
   try a brush with pressure-controlled size in your drawing app.

Active area
The rectangle represents the tablet in its original landscape orientation.
Drag the edges or corners to resize, drag inside to move, or start a new
rectangle in the shaded region. The selected area fills the chosen display.
The percentages are width and height relative to the full tablet. Changes
take effect on release and are saved. The smallest span is 6.25% per axis.

Match display adjusts the proportions for the screen and rotation. Centre
moves the selection to the middle. Full tablet restores the original mapping.
The dot tracks the pen. It turns orange outside the area, where pointer input
is ignored. Crossing the boundary ends a stroke; lift the tip to start again.

The tip is left click; the side switches are right and middle click. Drawing
shortcuts map Ctrl to Command. Use the rotation option for portrait use.
Closing the window leaves the driver running. Click the disc in the menu bar to
show the controls or quit. To run automatically, add the installed app under
System Settings > General > Login Items & Extensions > Open at Login.

If the tablet is busy, quit other tablet drivers and click Retry. If you see
no pressure, reconnect the USB tablet and reopen T501 Tablet. If the meter
works but a brush does not, check Accessibility and the brush's dynamics.
The app owns the T501 pen interface while active. Quit it to release the device.
To remove it, quit and move the app to the Bin. Remove any login item you added.

Source is included. To rebuild on macOS 27 with Apple Command Line Tools, copy
Source to a writable folder, open Terminal there and run:
    bash build.sh
This runs offline event tests and creates T501-Tablet.dmg. To also check USB
matching with the tablet connected, run PROBE=1 bash build.sh instead.
The build uses ad-hoc signing, not Apple notarisation. A rebuild may require
granting permissions again.
