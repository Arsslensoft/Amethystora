# Set up with your phone

Joining Wi-Fi by copying a password letter by letter from a sticker is the worst part of a new computer. Your phone already
knows the network, and can show it as a code.

```bash
ame system phone-setup
```

or Control, System, **Set up with your phone**. It is offered once in the first look, on a computer that has a camera and Wi-Fi.

## Wi-Fi

1. On your phone, open the Wi-Fi network you are on and choose **Share** (an Android phone has it under the network's name;
   an iPhone with iOS 18 or later shows the code under Passwords, Wi-Fi, the network, **Show Network QR Code**).
2. Hold the code up to this computer's camera. It shows you the network's name and asks before it joins.

The password goes from the code to the system's network settings and nowhere else: it is not shown, not written to a file and
not sent anywhere. A network that needs a login of its own, or uses an old kind of protection (WEP), is not joined this way.
If it does not connect, the profile it made is removed, so a wrong password is not tried again at every start.

An iPhone before iOS 18 shows no code, and a computer with no camera has nothing to read it: use Settings, Wi-Fi as usual.

## Language and time zone

Then a page on this computer, open for a few minutes and only on the network you just joined, takes the phone's language and time
zone: scan the code on the screen with the phone's camera, and press **Send to the computer**. You see what the phone sent and
choose **Use these**. The language takes effect the next time you log in.

- **It asks for your password once**, to open this one port of the firewall for those minutes. The rule is for your network's own
  addresses, never stays after the window closes, and is gone at a restart anyway.
- **The address holds a code made for this one time.** The page is used once, a wrong guess is a plain "not found", and twenty
  wrong guesses close it.
- **Nothing goes through a server.** The phone talks to this computer directly, on your own network.
- **Closing the window closes everything**: the camera, the page and the firewall's rule.

The keyboard layout is set in Settings, Keyboard, as before.
