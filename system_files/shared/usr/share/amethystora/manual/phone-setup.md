# Set up with your phone

Your phone already knows the Wi-Fi network, and can show it as a code: hold it up to this computer's camera instead of
typing the password.

```bash
ame system phone-setup
```

Or Control, System, **Set up with your phone**. The first look offers it once, on a computer that has a camera and Wi-Fi.

## Wi-Fi

1. On your phone, open the Wi-Fi network you are on and choose **Share** (an Android phone has it under the network's name;
   an iPhone with iOS 18 or later shows the code under Passwords, Wi-Fi, the network, **Show Network QR Code**).
2. Hold the code up to this computer's camera. It shows you the network's name and asks before it joins.

![A code shown, and Wi-Fi joined](media/phone-setup-wifi.webm)

- **The password goes to the system's network settings and nowhere else**: it is not shown, not written to a file by this
  program and not sent anywhere. The system keeps it, as for any network joined in Settings, so **every account here
  connects to it**.
- **If the computer already knows the network,** its own profile is tried first and nothing in it is changed. Only if that
  does not connect is a profile of this program's added.
- **If it does not connect,** the profile it made is removed, so a wrong password is not tried again at every start.
- **Not joined this way:** a network that needs a login of its own, or uses an old kind of protection (WEP).

An iPhone before iOS 18 shows no code, and a computer with no camera has nothing to read it: use Settings, Wi-Fi as usual.

## Language and time zone

Next, this computer takes the phone's language and time zone:

1. Scan the code on this computer's screen with the phone's camera, and press **Send to the computer** on the page that
   opens.
2. See here what the phone sent, and choose **Use these**. The language takes effect the next time you log in.

![The phone sends its language and time](media/phone-setup-language.webm)

- **It asks for your password once**, to open this one port of the firewall for a few minutes, only for your network's own
  addresses. The rule never stays after the window closes, and is gone at a restart anyway.
- **The page is used once**, and only the phone that loaded it can answer. Its address holds a code made for this one time;
  a wrong guess is a plain "not found", and twenty close the page.
- **The address travels unencrypted, so do this on a network you trust.**
- **Nothing goes through a server.** The phone talks to this computer directly, on your own network.
- **Closing the window closes everything**: the camera, the page and the firewall's rule.

The keyboard layout is set in Settings, Keyboard, as before.
