# Corellia (EXPERIMENTAL, 2026-12-09): open the bank menu wherever the player is, without the Pioneer 2 counter.

# The Pioneer 2 counter menus are created through a table at 0x009CF100 (59NL), one 0x14-byte record per counter in
# bb_p2_menu order: name, two functions, create(TObjPlayer*), is_open(). Record 5 is "CHECK ROOM" (the bank):
# create = 0x006D6D98, which allocates the bank menu (0x4C bytes, vtable 0x00B3B880) and sends 6xBB to request the
# bank contents; is_open reads [0x00A95EDC]. The counter's own code checks the player's state and that no counter menu
# is open, then calls create(player). This function does the same for the local player, skipping the counter (and its
# camera move), which only exists on the Pioneer 2 floor.
# The bank menu also needs the bank data object at [0x00A95EE0] (0x12C8 bytes: 200 item slots).
# Only the CITY and LABO scenes create it (scene setup table 0x009FF920 runs 0x006CA2A0; teardown 0x006C89B8 frees
# it), so on a field floor it is null and the menu crashes. We create it first when it is missing. 0x006CA2A0 reuses an
# existing object, so the city's own setup adopts ours later and its teardown frees it: nothing leaks.
# Finally, the client's subcommand dispatcher (table 0x00A0FBA0: u16 subcommand, u16 scene mask, handler) only runs a
# handler when mask & scene_masks[scene] (0x00A10160: CITY 02, field 04, lobby 01). The 6xBC (bank contents) entry at
# 0x00A100E8 has mask 0002, so outside Pioneer 2 the contents are dropped and the menu waits forever with the player
# hidden. We widen it to 0006 (city + field). The server only sends 6xBC in reply to this client's own 6xBB, which only
# the bank menu sends, and we create the data object before opening the menu.
# The counter window also draws from a resource at [0x00A96338], loaded by another city-only setup routine
# (0x006DBEAC; teardown 0x006DBD80). Null in the field, so the draw step crashed at 0x0070B080. We load it when missing.
# 0x006DBEAC overwrites [0x00A96338] without freeing it, so a field use followed by entering the city would leak our
# copy; we redirect its first instruction (mov eax, [0x00A962BC], 5 bytes) to a guard that returns when the resource is
# already loaded (the city's teardown still frees it). Installed once, like the update hook below.
# Opening a counter menu also hides every player (0x00692804 sets 0x02000000 in [player + 0x30], called for slots 0-3
# from 0x006DC7D4; 0x00010000 in the same word is the input lock, which we keep) and starts a camera task (0x004D5FF0,
# vtable 0x00AFC7D8, stored at [menu + 0x48]): it pushes camera mode 9 (fixed, no stick input), copies the current view
# ([0x00A48A54] + 0x178: eye, target) to its +0x1C/+0x28, then eases every frame towards preset [+0x34] in the 24-byte
# table at 0x00909260 (bank = preset 4: the Pioneer 2 counter, under the map in the field). So before opening the menu
# we snapshot the current view into a preset-shaped slot inside our hook's memory, and pick the index for which
# 0x00909260 + 24 * index lands on it. We hook the bank menu's per-frame update (vtable 0x00B3B880 slot 9 at
# 0x00B3B8A4, normally 0x006C9318; the vtable belongs to the bank menu alone): after the normal update, outside
# Pioneer 2 (scene [0x00AAFC9C] != 0; the Lab is scene 0 too), it clears the hide bit on all players and, once the
# camera task exists, points it at our slot, so the fixed camera holds the view the player had. On close the game pops
# back to the follow camera from that same view. (Fallback if no slot index: put camera mode 9 back to 0.)
# Both hooks are installed once, the first time this function runs, and stay for the session.

# Return value (shown when run via $patch): 0 = opened, 1 = the bank menu was already open, 2 = no local player,
# 3 = the bank data object could not be created.
# 59NL only: the other versions' addresses have not been found.

.meta name="Bank anywhere"
.meta description=""
.meta visibility="hidden"
.meta show_return_value="1"

.versions 59NL

entry_ptr:
reloc0:
  .data   start

start:
  mov       eax, [0x00A95EDC]        # bank menu is_open
  test      eax, eax
  jnz       already_open

  mov       eax, [0x00A95EE0]        # bank data object (city-only)
  test      eax, eax
  jnz       have_data
  mov       eax, 0x006CA2A0          # create bank data object
  call      eax
  mov       eax, [0x00A95EE0]
  test      eax, eax
  jz        no_data

have_data:
  mov       word [0x00A100EA], 0x0006  # accept 6xBC (bank contents) in the field too
  mov       eax, [0x00A96338]        # counter-window text resource (city-only)
  test      eax, eax
  jnz       have_text
  mov       eax, 0x006DBEAC          # load it (uses the client language)
  call      eax
have_text:
  cmp       byte [0x006DBEAC], 0xA1  # text resource guard not installed yet?
  jne       guard_done
  call      install_text_guard
guard_done:
  cmp       dword [0x00B3B8A4], 0x006C9318  # bank menu update hook not installed yet?
  jne       hook_done
  call      install_update_hook
hook_done:
  mov       edx, [0x00B3B8A4]        # our hook's memory
  add       edx, view_slot - update_start
  xor       eax, eax
  cmp       edx, 0x00909260
  jb        store_index              # slot below the table: no index (fallback)
  mov       eax, edx
  sub       eax, 0x00909260
  add       eax, 23
  push      edx
  xor       edx, edx
  mov       ecx, 24
  div       ecx                      # eax = index of the first whole 24-byte entry inside view_slot
  pop       edx
store_index:
  mov       ecx, [0x00B3B8A4]
  add       ecx, view_index - update_start
  mov       [ecx], eax
  test      eax, eax
  jz        snapshot_done
  imul      eax, eax, 24
  add       eax, 0x00909260          # our preset entry
  mov       edx, [0x00A48A54]        # camera manager
  mov       ecx, [edx + 0x178]       # current eye
  mov       [eax], ecx
  mov       ecx, [edx + 0x17C]
  mov       [eax + 4], ecx
  mov       ecx, [edx + 0x180]
  mov       [eax + 8], ecx
  mov       ecx, [edx + 0x184]       # current target
  mov       [eax + 0x0C], ecx
  mov       ecx, [edx + 0x188]
  mov       [eax + 0x10], ecx
  mov       ecx, [edx + 0x18C]
  mov       [eax + 0x14], ecx
snapshot_done:
  push      dword [0x00A9C4F4]       # local client id
  mov       eax, 0x0068D5A8          # get_player_object(client_id)
  call      eax
  add       esp, 4
  test      eax, eax
  jz        no_player

  push      eax                      # TObjPlayer*
  mov       eax, 0x006D6D98          # CHECK ROOM create(player)
  call      eax
  add       esp, 4
  xor       eax, eax
  ret

already_open:
  mov       eax, 1
  ret

no_player:
  mov       eax, 2
  ret

no_data:
  mov       eax, 3
  ret

install_update_hook:
  pop       ecx
  push      0                        # write the address (vtable slot), not a call opcode
  push      0x00B3B8A4               # bank menu vtable slot 9 (update)
  push      update_end - update_start
  call      update_end
update_start:  # [thiscall](BankMenu* this @ ecx) -> void
  push      ecx
  mov       eax, 0x006C9318          # original update
  call      eax
  pop       ecx
  push      eax
  cmp       dword [0x00AAFC9C], 0    # scene: 0 = Pioneer 2 / Lab, where the counter camera is right
  je        update_done
  push      esi
  push      edi
  mov       esi, [0x00B3B8A4]        # our own base
  add       esi, view_index - update_start
  mov       eax, [esi]               # preset index of our view slot (0 = none)
  test      eax, eax
  jnz       freeze_camera
  cmp       byte [0x00A489F4], 9     # fallback: leave the fixed counter shot
  jne       unhide_start
  mov       byte [0x00A489F4], 0
  jmp       unhide_start
freeze_camera:
  mov       edi, [ecx + 0x48]        # bank camera task
  test      edi, edi
  jz        unhide_start
  cmp       [edi + 0x34], eax
  je        unhide_start
  mov       [edi + 0x34], eax        # ease towards our slot instead of the counter
  imul      eax, eax, 24
  add       eax, 0x00909260
  mov       edx, [eax]               # restart the ease from our view too
  mov       [edi + 0x1C], edx
  mov       edx, [eax + 4]
  mov       [edi + 0x20], edx
  mov       edx, [eax + 8]
  mov       [edi + 0x24], edx
  mov       edx, [eax + 0x0C]
  mov       [edi + 0x28], edx
  mov       edx, [eax + 0x10]
  mov       [edi + 0x2C], edx
  mov       edx, [eax + 0x14]
  mov       [edi + 0x30], edx
  lea       edx, [eax + 0x0C]
  push      edx                      # target
  push      eax                      # eye
  mov       eax, 0x004D33C0          # set fixed camera eye/target now (no one-frame flash)
  call      eax
  add       esp, 8
unhide_start:
  xor       esi, esi
unhide_player:
  push      esi
  mov       eax, 0x0068D5A8          # get_player_object(client_id)
  call      eax
  add       esp, 4
  test      eax, eax
  jz        unhide_next
  and       dword [eax + 0x30], 0xFDFFFFFF  # clear "hidden"; keep the input lock (0x00010000)
unhide_next:
  inc       esi
  cmp       esi, 4
  jl        unhide_player
  pop       edi
  pop       esi
update_done:
  pop       eax
  ret
view_index:
  .data     0
view_slot:                           # 24-byte preset entry (eye, target) lands somewhere in here
  .data     0
  .data     0
  .data     0
  .data     0
  .data     0
  .data     0
  .data     0
  .data     0
  .data     0
  .data     0
  .data     0
  .data     0
update_end:
  push      ecx
  jmp       write_call_to_code

install_text_guard:
  pop       ecx
  push      -5                       # write a jmp over 5 bytes
  push      0x006DBEAC               # city setup: load counter-window text resource
  push      guard_end - guard_start
  call      guard_end
guard_start:
  cmp       dword [0x00A96338], 0
  jne       guard_skip               # already loaded (by us, in the field): keep it
  mov       eax, [0x00A962BC]        # the instruction the jmp replaced
  push      0x006DBEB1
  ret                                # continue the original routine
guard_skip:
  ret
guard_end:
  push      ecx
  jmp       write_call_to_code

write_call_to_code:
  .include  WriteCallToCode
