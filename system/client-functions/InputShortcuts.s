# Corellia (2026-12-17): four chat commands on a button or key chord, for controller and keyboard alike:
#   RB + D-pad, or Ctrl + arrow keys:  Up = $openbank, Right = $opentekker, Down = $bank toggle, Left = $openshop
# The text is sent as ordinary chat, so the server runs it as a command. This replaces the padchat.asi client plugin
# (which had no keyboard chord and could not be switched off in the Patches menu).
#
# How (all addresses 59NL):
# - The client runs its F-key handler, handle_chat_shortcuts (0x00713D40), once per frame at 0x00713C36. We retarget
#   that call to our code, which calls the original first. Writing the call again (e.g. after logging in again, or over
#   the hook of an old padchat.asi) is harmless, since we always call the original by its address.
# - We repeat the F-key handler's own checks, so a chord works exactly where F1 would: panel flag bit 8, the panel's
#   window not visible (0x00730F5C), a local player (0x0068D5A8), no menu open on that player (0x00689410). We also do
#   nothing while the Start menu is up ([0x00A97F44] != 0), because the D-pad and the arrow keys navigate it.
# - Controller buttons held: the client's decoded pad record (0x00AAE770 + 0x34). RB = 0x20, D-pad Up/Down/Left/Right =
#   0x10000/0x20000/0x40000/0x80000.
# - Keys held: the third dword of the client's key bitmap (0x00A9CAA0 + 0x98, key codes 0x40-0x5F). Ctrl (either side)
#   is code 0x56 and the arrow keys Left/Down/Up/Right are 0x5C/0x5D/0x5E/0x5F. The client reads the keyboard through
#   DirectInput in foreground mode, so keys pressed in another window are not seen. Keys are turned into the matching
#   pad bits, so both chords share one path.
# - 0x0077D6E4 ([cdecl](entry*)) sends a chat shortcut entry (u32 type, 1 = text, then 0x50 UTF-16 characters). It is
#   what F1-F12 use, and applies the client's chat cooldown. The character's own chat shortcuts are not touched.

.meta visibility="all"
.meta name="Input shortcuts"
.meta description="Open bank, shop or\ntekker: RB + D-pad\nor Ctrl + arrows"

.versions 59NL

entry_ptr:
reloc0:
  .data     start

write_call_func:
  .include  WriteCallToCode

start:
  pop       ecx
  push      5
  push      0x00713C36
  push      patch_code_end - patch_code
  call      patch_code_end

patch_code:  # [std](UIPanel* this @ ecx) -> void
  push      ecx
  mov       eax, 0x00713D40  # handle_chat_shortcuts
  call      eax
  pop       ecx
  pushad
  mov       esi, ecx  # esi = panel
  call      patch_code_get_ip
patch_code_get_ip:
  pop       ebx

  # edi = buttons held, with the keyboard chord's keys added as pad bits
  mov       edi, [0x00AAE7A4]
  mov       eax, [0x00A9CB38]
  test      eax, 0x00400000  # Ctrl
  jz        patch_code_not_ctrl
  or        edi, 0x00000020
patch_code_not_ctrl:
  test      eax, 0x40000000  # Up
  jz        patch_code_not_up
  or        edi, 0x00010000
patch_code_not_up:
  test      eax, 0x20000000  # Down
  jz        patch_code_not_down
  or        edi, 0x00020000
patch_code_not_down:
  test      eax, 0x10000000  # Left
  jz        patch_code_not_left
  or        edi, 0x00040000
patch_code_not_left:
  test      eax, 0x80000000  # Right
  jz        patch_code_not_right
  or        edi, 0x00080000
patch_code_not_right:

  # edx = directions pressed this frame (not held in the previous one), so each press sends once
  mov       ecx, ebx
  add       ecx, patch_code_prev_held - patch_code_get_ip
  mov       edx, [ecx]
  mov       [ecx], edi
  not       edx
  and       edx, edi
  and       edx, 0x000F0000
  jz        patch_code_done
  test      edi, 0x00000020
  jz        patch_code_done

  # edi = entry to send
  mov       edi, ebx
  add       edi, patch_code_entry_up - patch_code_get_ip
  test      edx, 0x00010000
  jnz       patch_code_have_entry
  add       edi, 0xA4
  test      edx, 0x00080000
  jnz       patch_code_have_entry
  add       edi, 0xA4
  test      edx, 0x00020000
  jnz       patch_code_have_entry
  add       edi, 0xA4
patch_code_have_entry:

  test      byte [esi + 0x1E], 8
  jnz       patch_code_done
  mov       ecx, [esi + 0x20]
  mov       eax, 0x00730F5C  # is_window_visible
  call      eax
  test      eax, eax
  jnz       patch_code_done
  push      dword [0x00A9C4F4]
  mov       eax, 0x0068D5A8  # get_player_object
  call      eax
  add       esp, 4
  test      eax, eax
  jz        patch_code_done
  mov       ecx, eax
  mov       eax, 0x00689410  # is_menu_open
  call      eax
  test      eax, eax
  jnz       patch_code_done
  cmp       dword [0x00A97F44], 0  # Start menu
  jne       patch_code_done

  push      edi
  mov       eax, 0x0077D6E4  # send_chat_shortcut
  call      eax
  add       esp, 4

patch_code_done:
  popad
  ret

patch_code_prev_held:
  .data     0
patch_code_entry_up:
  .data     1
  .binary   '$openbank'
  .zero     0x8E
patch_code_entry_right:
  .data     1
  .binary   '$opentekker'
  .zero     0x8A
patch_code_entry_down:
  .data     1
  .binary   '$bank toggle'
  .zero     0x88
patch_code_entry_left:
  .data     1
  .binary   '$openshop'
  .zero     0x8E

patch_code_end:
  push      ecx
  jmp       write_call_func
