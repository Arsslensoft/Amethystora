#!/usr/bin/python3
"""pam.py SERVICE ACCOUNT: what a login screen does with a password, for the suites (run as root).

PAM's own authentication of ACCOUNT by /etc/pam.d/SERVICE, each question answered with the next line of standard input
(nothing once they are used up). Prints what the modules ask and say. Ends with 0 when the account is let in, else 1.
The image has no program for this."""
import ctypes
import ctypes.util
import sys

PROMPTS = (1, 2)  # PAM_PROMPT_ECHO_OFF, PAM_PROMPT_ECHO_ON


class Message(ctypes.Structure):
    _fields_ = [("style", ctypes.c_int), ("text", ctypes.c_char_p)]


class Response(ctypes.Structure):
    _fields_ = [("text", ctypes.c_void_p), ("code", ctypes.c_int)]


CONVERSE = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.POINTER(Message)),
                            ctypes.POINTER(ctypes.POINTER(Response)), ctypes.c_void_p)


class Conversation(ctypes.Structure):
    _fields_ = [("converse", CONVERSE), ("data", ctypes.c_void_p)]


libc = ctypes.CDLL(None)
libc.calloc.restype = ctypes.c_void_p
libc.calloc.argtypes = [ctypes.c_size_t, ctypes.c_size_t]
libc.strdup.restype = ctypes.c_void_p
libc.strdup.argtypes = [ctypes.c_char_p]
libpam = ctypes.CDLL(ctypes.util.find_library("pam") or "libpam.so.0")
libpam.pam_start.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.POINTER(Conversation), ctypes.POINTER(ctypes.c_void_p)]
libpam.pam_authenticate.argtypes = [ctypes.c_void_p, ctypes.c_int]
libpam.pam_strerror.argtypes = [ctypes.c_void_p, ctypes.c_int]
libpam.pam_strerror.restype = ctypes.c_char_p
libpam.pam_end.argtypes = [ctypes.c_void_p, ctypes.c_int]


@CONVERSE
def converse(count, messages, responses, _data):
    # PAM frees the answers itself, so they are the C library's
    answers = ctypes.cast(libc.calloc(count, ctypes.sizeof(Response)), ctypes.POINTER(Response))
    for index in range(count):
        message = messages[index].contents
        print((message.text or b"").decode(errors="replace"), flush=True)
        if message.style in PROMPTS:
            answers[index].text = libc.strdup(sys.stdin.readline().rstrip("\n").encode())
    responses[0] = answers
    return 0


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    handle = ctypes.c_void_p()
    conversation = Conversation(converse, None)
    result = libpam.pam_start(sys.argv[1].encode(), sys.argv[2].encode(), ctypes.byref(conversation), ctypes.byref(handle))
    if result != 0:
        sys.exit(f"pam.py: PAM did not start for {sys.argv[1]} ({result})")
    result = libpam.pam_authenticate(handle, 0)
    print(f"pam.py: {libpam.pam_strerror(handle, result).decode()}", flush=True)
    libpam.pam_end(handle, result)
    sys.exit(0 if result == 0 else 1)


main()
