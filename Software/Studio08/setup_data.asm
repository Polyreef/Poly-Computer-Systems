; The file "Setup data" on the disks that Disk maker makes, for app_setup.asm

SETUP_SIGN   = 'S' ; Its first byte
SETUP_KIND   = 1
SETUP_BANKS  = 2   ; High memory that it needs, as in the header of the app
SETUP_NAME   = 3   ; Name of its file, it is also the folder for DOS
SETUP_TITLE  = SETUP_NAME + NAME_BYTES
SETUP_BYTES  = SETUP_TITLE + NAME_BYTES

SETUP_DESK08 = 1
SETUP_DOS    = 2
