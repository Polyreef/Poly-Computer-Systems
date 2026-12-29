; Part 1 of Studio: searching, moving lines, projects, and starting the other
; apps of Studio08

SESSION_BYTES = DESKTOP_STATE_BYTES + NAME_BYTES + 3

command_key: ; Y = key, with Control or a function key
  IFEQ Y, KEY_F1, help
  IFEQ Y, KEY_F1 + 7, @build
  IFEQ Y, KEY_F9, @run
  IFEQ Y, KEY_F1 + 4, @debug
  IFEQ Y, 'X' - $40, cut_lines
  IFEQ Y, 'C' - $40, copy_lines
  IFEQ Y, 'V' - $40, paste_lines
  IFEQ Y, 'Z' - $40, undo_line
  IFEQ Y, 'A' - $40, select_all
  IFEQ Y, 'F' - $40, find
  IFEQ Y, 'N' - $40, find_next
  IFEQ Y, 'G' - $40, ask_line
  IFEQ Y, 'S' - $40, @save
  GOTO loop
@save:
  LDI Z, 2
  GOTO file_command
@build:
  LDI X, JOB_BUILD
  GOTO start_builder
@run:
  LDI X, JOB_RUN
  GOTO start_builder
@debug:
  LDI X, JOB_DEBUG
  GOTO start_builder

;------------------------------------ Menus -----------------------------------

edit_menu: ; Z = item
  IFEQ Z, 0, cut_lines
  IFEQ Z, 1, copy_lines
  IFEQ Z, 2, paste_lines
  IFEQ Z, 4, undo_line
  GOTO select_all

;---------------------------------- Searching ---------------------------------

search_menu: ; Z = item
  IFEQ Z, 0, find
  IFEQ Z, 1, find_next
  IFEQ Z, 3, ask_line
  CALL word_here ; The name under the cursor
  TEXT text_go_name
  INT INPUT
  IFEQ X, 0, loop
  LDI X, 1
  GOTO start_search

find:
  LDI Z, 0
@copy:
  GET X, searched, Z
  SET input_text, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @copy
  TEXT text_find
  INT INPUT
  IFEQ X, 0, loop
  LDI X, 0
start_search:
  STORE search_names, X
  LDI Z, 0
@keep:
  GET X, input_text, Z
  CALL small
  SET searched, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @keep
  GOTO search
find_next:
  PUT search_names, 0

; Goes to the next line with the text searched
search:
  LOAD X, searched
  IFEQ X, 0, loop
  COPY shown_length, current_length ; The rest of this line
  LDI X, current >> 8
  STORE match_page, X
  LOAD Z, column
  ADI Z, 1
  CALL match_line
  IFNZ X, @here
  COPY2 first, line_number ; The lines after it
  LOADW after_start
@below:
  LOAD X, after_end
  EOR X, Y
  IFNZ X, @line
  LOAD X, after_end + 1
  EOR X, Z
  IFEQ X, 0, @from_start
@line:
  CALL fetch_line
  STOREW place
  INC2 first
  CALL match_fetched
  IFNZ X, @found
  LOADW place
  GOTO @below

@from_start:
  PUT2 first, $FFFF
  LDI Y, 0
  LDI Z, 0
@above:
  IFLESS2 before_end, @above_line
  LDI X, current >> 8 ; The start of the first one
  STORE match_page, X
  COPY shown_length, current_length
  LDI Z, 0
  CALL match_line
  IFNZ X, @here
  TEXT text_not_found
  LDI X, 0
  INT ASK
  GOTO loop
@above_line:
  CALL fetch_line
  STOREW place
  INC2 first
  CALL match_fetched
  IFNZ X, @found
  LOADW place
  GOTO @above

@here: ; Column Y
  LDR X, Y
  GOTO set_column
@found:
  PSH Y
  CALL stop_marking
  LOADW first
  CALL go_to_line
  POP X
  GOTO set_column

match_fetched:
  LDI X, fetched >> 8
  STORE match_page, X
  LDI Z, 0

; X is not 0 if searched is in the line from place Z, Y = its place
match_line:
  LOAD X, match_page
  STORE @first + 1, X
  STORE @character + 1, X
  LOAD X, search_names
  IFNZ X, @name
@next:
  LOAD X, shown_length
  IFLESS Z, X, @possible
  LDI X, 0
  RTS
@possible: ; Most places are wrong because of the first letter
  LOAD Y, searched
@first:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  EOR X, Y
  LDI Y, $DF ; The size of the letters does not matter
  AND X, Y
  IFEQ X, 0, @try
  ADI Z, 1
  GOTO @next
@try:
  CALL @compare
  IFNZ X, @end
  ADI Z, 1
  GOTO @next
@end:
  LDR Y, Z
  RTS

@name: ; Only at the start of the line, or after .MAC
  IFNZ Z, @no
  CALL @compare
  IFNZ X, @whole
  CALL @character
  IFEQ X, '.', @macro
@no:
  LDI X, 0
  RTS
@macro:
  LDI Z, 1
  CALL @character
  LDI Y, $DF
  AND X, Y
  IFEQ X, 'M', @maybe
  GOTO @no
@maybe:
  LDI Z, 5
  CALL @compare
  IFEQ X, 0, @no
@whole: ; Y = the place after it
  LOAD X, shown_length
  IFSAME X, Y, @end
  PSH Z
  LDR Z, Y
  CALL @character
  POP Z
  CALL is_name
  IFNZ X, @no
  LDI X, 1
  GOTO @end

@compare: ; X is not 0 if it is at Z, Y = the place after it
  LDI Y, 0
  PSH Z
@letter:
  GET X, searched, Y
  IFEQ X, 0, @same
  LOAD X, shown_length
  IFSAME X, Z, @different
  CALL @character
  CALL small
  STORE match_letter, X
  GET X, searched, Y
  LOAD M, match_letter
  EOR X, M
  IFNZ X, @different
  ADI Y, 1
  ADI Z, 1
  GOTO @letter
@same:
  LDR Y, Z
  POP Z
  LDI X, 1
  RTS
@different:
  POP Z
  LDI X, 0
  RTS
@character:
  LDI M, 0 ; Patched
  LDR N, Z
  LDM X
  RTS

small: ; X = small letter, Y and Z do not change
  IFLT X, 'A', @end
  IFLT X, 'Z' + 1, @change
@end:
  RTS
@change:
  ADI X, 32
  RTS

is_name: ; X is not 0 if it can be in a name
  IFLT X, '0', @maybe_dot
  IFLT X, '9' + 1, @yes
  IFLT X, '@', @no
  IFLT X, 'Z' + 1, @yes
  IFEQ X, '_', @yes
  IFLT X, 'a', @no
  IFLT X, 'z' + 1, @yes
@no:
  LDI X, 0
  RTS
@maybe_dot:
  IFEQ X, '.', @yes
  GOTO @no
@yes:
  LDI X, 1
  RTS

; input_text = the word at the cursor, or nothing
word_here:
  LOAD Z, column
@back:
  IFEQ Z, 0, @start
  SUI Z, 1
  GET X, current, Z
  CALL is_name
  IFNZ X, @back
  ADI Z, 1
@start:
  LDI Y, 0
@next:
  LOAD X, current_length
  IFSAME X, Z, @end
  GET X, current, Z
  CALL is_name
  IFEQ X, 0, @end
  IFEQ Y, NAME_BYTES - 1, @end
  GET X, current, Z
  SET input_text, Y, X
  ADI Z, 1
  ADI Y, 1
  GOTO @next
@end:
  LDI X, 0
  SET input_text, Y, X
  RTS

ask_line:
  PUT input_text, 0
  TEXT text_go_line
  INT INPUT
  IFEQ X, 0, loop
  LDI X, 0
  STORE first, X
  STORE first + 1, X
  LDI Z, 0
@digit:
  GET X, input_text, Z
  SUI X, '0'
  IFLT X, 10, @more
  LOADW first
  LDR X, Y
  IOR X, Z
  IFEQ X, 0, loop
  LDI X, 1
  CALL sub2
  GOTO @go
@more: ; first * 10 + X
  PSH Z
  PSH X
  LOADW first
  LDI X, 9
@times:
  PSH X
  LOAD X, first + 1
  CALL add2
  LOAD X, first
  ADD Y, X
  POP X
  SUI X, 1
  IFNZ X, @times
  POP X
  CALL add2
  STOREW first
  POP Z
  ADI Z, 1
  GOTO @digit
@go:
  PSH Y
  PSH Z
  CALL stop_marking
  POP Z
  POP Y
  CALL go_to_line
  GOTO loop

;------------------------------------ Lines -----------------------------------

undo_line: ; The two are swapped, so it can be undone too
  LOAD X, line_changed
  IFEQ X, 0, loop
  LDI Z, 0
@next:
  GET X, current, Z
  GET Y, undo, Z
  SET undo, Z, X
  SET current, Z, Y
  ADI Z, 1
  IFLT Z, LINE_MAX, @next
  LOAD X, current_length
  LOAD Y, undo_length
  STORE undo_length, X
  STORE current_length, Y
  LDI X, 0
  GOTO set_column

select_all:
  PUT2 marked, 0
  LOADW line_count
  CALL go_to_line
  PUT selecting, 1
  CALL all_dirty
  GOTO loop

; first = the first selected line, block = how many
selection:
  LOADW line_number
  LOAD X, selecting
  IFNZ X, @many
  STOREW first
  PUT2 block, 1
  RTS
@many:
  STOREW block
  LOADW marked
  IFLESS2 line_number, @marked_first
  STOREW block
  LOADW line_number
@marked_first:
  STOREW first
  LOADW block
  LOAD X, first + 1
  CALL sub2
  LOAD X, first
  SUB Y, X
  LDI X, 1
  CALL add2
  STOREW block
  RTS

; The selected lines -> the file Clipboard, X is not 0 if there is a problem
keep_lines:
  CALL selection
  LOADW first
  CALL go_to_line
  CALL studio_folder
  IFNZ X, @problem
  TEXT name_clipboard
  INT FILE_DELETE
  LDI X, TYPE_TEXT
  TEXT name_clipboard
  INT FILE_CREATE
  IFNZ X, @problem
  CALL write_start
  LDI Z, 0
@current:
  LOAD X, current_length
  IFSAME X, Z, @rest
  GET X, current, Z
  CALL write_byte
  ADI Z, 1
  GOTO @current
@rest:
  LDI X, '\n'
  CALL write_byte
  COPY2 count, block
  LOADW after_start
@line:
  STOREW place
  DEC2 count
  LOADW count
  IOR Y, Z
  IFEQ Y, 0, @end
  LOADW place
@next:
  CALL store_next
  CALL write_byte
  IFEQ X, '\n', @line
  GOTO @next
@end:
  CALL write_end
  PSH X
  INT FILE_CLOSE
  POP Y
  IOR X, Y
  IFNZ X, @problem
  RTS
@problem:
  TEXT text_no_clipboard
  LDI X, 0
  INT ASK
  LDI X, 1
  RTS

copy_lines:
  COPY2 returned, line_number
  CALL keep_lines
  LOADW returned
  CALL go_to_line
  CALL stop_marking
  GOTO loop

cut_lines:
  CALL keep_lines
  IFNZ X, loop
  CALL remove_lines
  GOTO loop

delete_lines: ; The mark is not shown any more, but it is still known
  PUT selecting, 1
  CALL selection
  LOADW first
  CALL go_to_line
  CALL remove_lines
  GOTO loop

; Removes block lines from the current one
remove_lines:
  PUT modified, 1
  PUT selecting, 0
  LOADW block
  LDI X, 1
  CALL sub2
  STOREW count
  LOADW after_start
  CALL scan_down
  STOREW after_start
  LOADW line_count
  LOAD X, block + 1
  CALL sub2
  LOAD X, block
  SUB Y, X
  STOREW line_count
  CALL is_last
  IFNZ X, @last
  CALL pull_next
  GOTO @ready
@last:
  LOADW line_number
  IOR Y, Z
  IFNZ Y, @previous
  PUT current_length, 0 ; Nothing is left
  PUT2 line_count, 1
  GOTO @ready
@previous:
  CALL pull_previous
  DEC2 line_number
@ready:
  LDI X, 0
  STORE column, X
  STORE wanted, X
  STORE line_changed, X
  CALL show_line
  CALL show_column
  GOTO all_dirty

paste_lines: ; Above the current line
  CALL studio_folder
  IFNZ X, loop
  TEXT name_clipboard
  INT FILE_OPEN
  IFNZ X, loop
  LOAD X, FILE_SIZE + 1
  LOAD Y, before_end
  ADD X, Y
  IFLESS X, Y, @full
  ADI X, 3
  LOAD Y, after_start
  IFLESS X, Y, @fits
@full:
  TEXT text_full
  LDI X, 0
  INT ASK
  GOTO loop
@fits:
  PUT modified, 1
  CALL read_start
@next:
  CALL read_byte
  IFNZ Y, @end
  LOADW before_end
  CALL store_put
  STOREW before_end
  IFEQ X, '\n', @line
  GOTO @next
@line:
  INC2 line_number
  INC2 line_count
  GOTO @next
@end:
  PUT selecting, 0
  CALL show_line
  CALL all_dirty
  GOTO loop

;----------------------------------- Session ----------------------------------

studio_folder: ; X = FILE_...
  INT DOS_HOME
  TEXT name_studio
  INT FOLDER_OPEN
  RTS

; What Studio has to open: a file with an error, or the same as the last time
find_session:
  PUT2 session_line, 0
  PUT session_column, 0
  LOAD X, studio_job
  PSH X
  PUT studio_job, JOB_NONE
  POP X
  IFEQ X, JOB_ERROR, @error
  LOAD X, document
  IFNZ X, @end
  CALL studio_folder
  IFNZ X, @end
  TEXT name_session
  INT FILE_OPEN
  IFNZ X, @end
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  IFNZ X, @end
  LDI Z, 0
@folder:
  GET X, desktop_state, Z
  SET old_state, Z, X
  GET X, line_bits, Z
  SET desktop_state, Z, X
  ADI Z, 1
  IFLT Z, DESKTOP_STATE_BYTES, @folder
  LDI Z, 0
@name:
  GET X, line_bits + DESKTOP_STATE_BYTES, Z
  SET document, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name
  LOAD2 line_bits + DESKTOP_STATE_BYTES + NAME_BYTES
  STORE2 session_line
  COPY session_column, line_bits + DESKTOP_STATE_BYTES + NAME_BYTES + 2
  CALL document_folder ; Is it still there?
  IFNZ X, @missing
  TEXT document
  INT FILE_OPEN
  IFNZ X, @missing
@end:
  RTS
@error:
  LOAD2 studio_line
  LDI X, 1
  CALL sub2
  STORE2 session_line
  RTS
@missing:
  PUT document, 0
  LDI Z, 0
@back:
  GET X, old_state, Z
  SET desktop_state, Z, X
  ADI Z, 1
  IFLT Z, DESKTOP_STATE_BYTES, @back
  RTS

; Remembers the file and the cursor
write_session:
  LOAD X, name
  IFEQ X, 0, @end
  CALL studio_folder
  IFNZ X, @end
  TEXT name_session
  INT FILE_DELETE
  LDI X, TYPE_DATA
  TEXT name_session
  INT FILE_CREATE
  IFNZ X, @end
  LDI Z, 0
@folder:
  GET X, desktop_state, Z
  SET line_bits, Z, X
  ADI Z, 1
  IFLT Z, DESKTOP_STATE_BYTES, @folder
  LDI Z, 0
@name:
  GET X, name, Z
  SET line_bits + DESKTOP_STATE_BYTES, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name
  LOADW line_number
  STORE2 line_bits + DESKTOP_STATE_BYTES + NAME_BYTES
  COPY line_bits + DESKTOP_STATE_BYTES + NAME_BYTES + 2, column
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LDI Y, 0
  LDI Z, SESSION_BYTES
  INT FILE_WRITE
  INT FILE_CLOSE
@end:
  RTS

leave: ; Everything is saved or not needed
  CALL write_session
  RTS

;----------------------------------- Projects ---------------------------------

project_menu: ; Z = item
  IFEQ Z, 4, main_file
  LDR X, Z
  ADI X, JOB_BUILD

start_builder: ; X = JOB_...
  STORE job, X
  CALL save_first
  IFEQ X, 0, loop
  CALL write_session
  CALL find_main
  COPY studio_job, job
  TEXT name_builder
  GOTO start_tool

; document = the main file of the project: the file "Project" contains its name.
; Without that, it is the file that is open.
find_main:
  LDI Z, 0
@name:
  GET X, name, Z
  SET document, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name
  CALL document_folder
  IFNZ X, @end
  TEXT name_project
  INT FILE_OPEN
  IFNZ X, @end
  PUT IO_ADDR_H, line_bits >> 8
  PUT IO_ADDR_L, 0
  LDI X, 1
  INT FILE_READ
  IFNZ X, @end
  LDI Z, 0
@letter:
  GET X, line_bits, Z
  IFLT X, ' ', @last
  SET document, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES - 1, @letter
@last:
  IFEQ Z, 0, @end
  LDI X, 0
  SET document, Z, X
@end:
  RTS

main_file:
  CALL save_first
  IFEQ X, 0, loop
  LDI Z, 0
@name:
  GET X, name, Z
  SET found_word, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @name
  CALL write_main
  IFNZ X, @problem
  TEXT text_main_ready
  GOTO @show
@problem:
  TEXT text_no_file
@show:
  LDI X, 0
  INT ASK
  GOTO loop

; Writes the name in found_word to the file Project
write_main:
  CALL document_folder
  IFNZ X, @end
  TEXT name_project
  INT FILE_DELETE
  LDI X, TYPE_TEXT
  TEXT name_project
  INT FILE_CREATE
  IFNZ X, @end
  CALL write_start
  LDI Z, 0
@letter:
  GET X, found_word, Z
  IFEQ X, 0, @line_end
  CALL write_byte
  ADI Z, 1
  GOTO @letter
@line_end:
  LDI X, '\n'
  CALL write_byte
  CALL write_end
  PSH X
  INT FILE_CLOSE
  POP Y
  IOR X, Y
@end:
  RTS

new_project:
  PUT modal, 1
  TEXT template_window
  INT WINDOW_OPEN
@wait:
  INT WAIT_EVENT
  IFEQ X, EVENT_CONTROL, @template
  IFEQ X, EVENT_CLOSE, @cancel
  IFEQ X, EVENT_KEY, @key
  GOTO @wait
@key:
  IFEQ Y, KEY_ESCAPE, @cancel
  GOTO @wait
@cancel:
  CALL @close
  GOTO loop
@close:
  PUT modal, 0
  TEXT template_window
  INT WINDOW_CLOSE
  RTS
@template:
  STORE template, Y
  CALL @close
  PUT input_text, 0
  TEXT text_project_name
  INT INPUT
  IFEQ X, 0, loop
  LOAD X, input_text
  IFEQ X, 0, loop

  ; The folder is Desk08\Projects\name
  INT DOS_HOME
  TEXT name_projects
  INT FOLDER_CREATE
  INT DOS_HOME
  TEXT name_projects
  INT FOLDER_OPEN
  IFNZ X, @problem
  TEXT input_text
  INT FOLDER_CREATE
  IFNZ X, @problem
  LOAD X, dos_home
  ADI X, 1
  STORE desktop_state, X
  LDI Z, 0
@path:
  GET X, project_path, Z
  SET desktop_state + 1, Z, X
  ADI Z, 1
  IFLT Z, project_path_end - project_path, @path
  LDI Y, 0
@path_name:
  GET X, input_text, Y
  SET desktop_state + 1, Z, X
  ADI Y, 1
  ADI Z, 1
  IFNZ X, @path_name
  SET desktop_state + 1, Z, X

  LDI Z, 0 ; Its file is name.asm
@name:
  GET X, input_text, Z
  IFEQ X, 0, @name_end
  SET found_word, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES - 5, @name
@name_end:
  LDI Y, 0
@extension:
  GET X, name_extension, Y
  SET found_word, Z, X
  ADI Y, 1
  ADI Z, 1
  IFNZ X, @extension
  CALL write_main
  IFNZ X, @problem

  CALL studio_folder
  IFNZ X, @problem
  TEXT name_templates
  INT FOLDER_OPEN
  IFNZ X, @problem
  LOAD X, template
  TEXT template_names
@find:
  IFEQ X, 0, @open
  PSH X
@skip:
  LDR M, Y
  LDR N, Z
  LDM X
  ADI Z, 1
  IFNZ Z, @same_page
  ADI Y, 1
@same_page:
  IFNZ X, @skip
  POP X
  SUI X, 1
  GOTO @find
@open:
  INT FILE_OPEN
  IFEQ X, 0, project_ready
@problem:
  TEXT text_no_project
  LDI X, 0
  INT ASK
  GOTO loop

;------------------------------------- Tools ----------------------------------

tools_menu: ; Z = item
  IFEQ Z, 5, help
  SHL Z
  GET X, tool_names, Z
  ADI Z, 1
  GET Z, tool_names, Z
  LDR Y, X
  STOREW place
  CALL save_first
  IFEQ X, 0, loop
  CALL write_session
  LOADW place
  IFEQ Z, name_maker & $FF, @maker ; It needs the main file
  LDI Z, 0 ; The others can change the parts of this one
@document:
  GET X, name, Z
  SET document, Z, X
  ADI Z, 1
  IFLT Z, NAME_BYTES, @document
  GOTO start_ready
@maker:
  CALL find_main
  GOTO start_ready

help: ; Help shows what it knows about the word in input_text
  CALL word_here
  TEXT name_help
  STOREW place
  LOAD X, name
  LOAD Y, modified
  LDR Z, X
  IOR X, Y
  IFEQ X, 0, start_unnamed ; An empty window, there is nothing to save
  LOADW place
start_saved:
  STOREW place
  CALL save_first
  IFEQ X, 0, loop
  CALL write_session
start_unnamed:
  PUT document, 0
start_ready:
  PUT studio_job, JOB_NONE
  LOADW place

; Starts the app with the name at Y:Z in the folder of Studio08, it comes back
; here after that
start_tool:
  STOREW place
  PUT shell_return, 1
  CALL studio_folder
  LOADW place
  INT RUN
  PUT shell_return, 0
  PUT studio_job, JOB_NONE
  TEXT text_no_tool
  LDI X, 0
  INT ASK
  GOTO loop

tool_names:
  WORD name_designer
  WORD name_icons
  WORD name_sounds
  WORD name_maker

;------------------------------------- Texts ----------------------------------

template_window:
  WINDOW 7, 40, 26, 116, FLAG_CLOSE, text_template, 0, template_controls
template_controls:
  CONTROL CONTROL_BUTTON, 3, 6, 20, text_template_1
  CONTROL CONTROL_BUTTON, 3, 25, 20, text_template_2
  CONTROL CONTROL_BUTTON, 3, 44, 20, text_template_3
  CONTROL CONTROL_BUTTON, 3, 63, 20, text_template_4
  CONTROL CONTROL_BUTTON, 3, 82, 20, text_template_5
  .DEF CONTROL_END

text_template:   .DEF "New project", 0
text_template_1: .DEF "App with a window", 0
text_template_2: .DEF "App with files", 0
text_template_3: .DEF "Game", 0
text_template_4: .DEF "DOS program", 0
text_template_5: .DEF "Empty app", 0

template_names: .DEF "Window", 0, "Files", 0, "Game", 0, "DOS", 0, "Empty", 0

project_path: .DEF "Desk08", 0, "Projects", 0
project_path_end:

name_studio:    .DEF "Studio", 0
name_session:   .DEF "Session", 0
name_clipboard: .DEF "Clipboard", 0
name_project:   .DEF "Project", 0
name_projects:  .DEF "Projects", 0
name_templates: .DEF "Templates", 0
name_builder:   .DEF "Builder", 0
name_designer:  .DEF "Designer", 0
name_icons:     .DEF "Icon editor", 0
name_sounds:    .DEF "Sound editor", 0
name_maker:     .DEF "Disk maker", 0
name_help:      .DEF "Help", 0
name_extension: .DEF ".asm", 0

text_find:         .DEF "Find:", 0
text_go_line:      .DEF "Go to line:", 0
text_go_name:      .DEF "Go to the name:", 0
text_not_found:    .DEF "It was not found.", 0
text_no_clipboard: .DEF "The lines cannot be copied,\nthe disk may be full.", 0
text_project_name: .DEF "Name of the project:", 0
text_no_project:   .DEF "The project cannot be made.\nIs its name already used?", 0
text_no_file:      .DEF "The disk may be full.", 0
text_main_ready:   .DEF "Build and Run will use\nthis file from now on.", 0
text_no_tool:      .DEF "This tool is not installed.", 0

search_names: .RES 1 ; 1: only lines that define a name
match_page:   .RES 1
match_letter: .RES 1
