# Corellia (2026-12-10): open a Pioneer 2 counter menu -- the tool shop or the tekker -- wherever the player is.
# The same technique as BankAnywhere.s (read that first); this generalizes it to other counters. The server sets
# `which` before sending: 3 = ITEM STORE (tool shop), 6 = JUDGMENT (tekker), the record numbers of the counter menu
# table at 0x009CF100 (59NL, 0x14 bytes each: name, two functions, create(TObjPlayer*), is_open(slot)).
#   tool shop: create 0x006D6D18 (0x38-byte menu, vtable 0x00B3C9E0, constructor 0x006D9134), is_open [0x00A962E8 + 4*slot]
#   tekker:    create 0x006D6E1C (0x34-byte menu, vtable 0x00B3BE28, constructor 0x006CE490), is_open [0x00A960C8 + 4*slot]
# All counter menus share a base (0x006DC410), so the field needs the same fixes as the bank:
# - The shop contents (6xB6) and the tekker result (6xB9) are dropped outside Pioneer 2 by the subcommand dispatcher's
#   scene mask (table 0x00A0FBA0): 6xB6 at 0x00A100E2 and 6xB9 at 0x00A100F2 are 0002 (city). We widen the one we need
#   to 0006 (city + field). The server only sends them in reply to this client's own 6xB5/6xB8, which only these menus
#   send. Buying (reply 6xBE) and selling (6xC0) are already 0006.
# - The tool shop's item list buffer [0x00A96388] (0x168 bytes, 18 items) is allocated by 0x006DCBAC and freed by
#   0x006DCA38, a pair in the CITY scene setup table (0x009FF938). We allocate it when missing. 0x006DCBAC allocates
#   unconditionally, so entering the city afterwards would leak our copy: like the bank's text guard, its first
#   instruction (push 0x168, 5 bytes) is redirected to a guard that returns when the buffer already exists. The city's
#   teardown still frees it. The tekker keeps its state in static globals (0x00A960D8..) and needs nothing.
# - The counter-window text resource [0x00A96338] and its guard on 0x006DBEAC: exactly as BankAnywhere.s (whichever
#   function runs first installs the guard; both check for it).
# - Opening a counter hides every player, and the menu's camera task eases towards that counter's fixed shot, which is
#   under the map in the field. The task pointer is at [menu + 0x34] for the tool shop and [menu + 0x30] for the tekker
#   (the bank's is at +0x48). We hook the menu's per-frame update (vtable slot 9: tool shop 0x00B3CA04, normally
#   0x006D8DF0; tekker 0x00B3BE4C, normally 0x006CE528; each vtable belongs to that menu alone) with one template that
#   holds its own original-update address and camera offset. Outside Pioneer 2 it unhides the players and points the
#   camera task at a snapshot of the player's own view, taken just before the menu opens.
# Hooks are installed once per counter, the first time this function opens it, and stay for the session.
# Return value: 0 = opened, 1 = a counter menu (bank, tool shop or tekker) is already open, 2 = no local player,
# 3 = the tool shop buffer could not be allocated, 4 = `which` is not a supported counter.
# 59NL only: the other versions' addresses have not been found.
.meta name="Counter anywhere"
.meta description=""
.meta visibility="hidden"
.meta show_return_value="1"
.versions 59NL
entry_ptr:
reloc0:
  .data   start

which:
  .data   3

# Per-counter parameters: create, is_open array, vtable slot 9 address, original update, camera task offset,
# subcommand mask address, needs the tool shop buffer.
params_shop:
  .data   0x006D6D18
  .data   0x00A962E8
  .data   0x00B3CA04
  .data   0x006D8DF0
  .data   0x00000034
  .data   0x00A100E2
  .data   1
params_tekker:
  .data   0x006D6E1C
  .data   0x00A960C8
  .data   0x00B3BE4C
  .data   0x006CE528
  .data   0x00000030
  .data   0x00A100F2
  .data   0

start:
  push      ebx
  push      esi
  push      edi
  call      get_ip
get_ip:
  pop       ebx                      # ebx = address of get_ip
  mov       esi, ebx
  add       esi, which - get_ip
  mov       eax, [esi]
  mov       esi, ebx
  cmp       eax, 3
  jne       not_shop
  add       esi, params_shop - get_ip
  jmp       have_params
not_shop:
  cmp       eax, 6
  jne       bad_which
  add       esi, params_tekker - get_ip
have_params:                         # esi = this counter's parameters

  # Refuse while any counter menu is open (the counter's own code checks the same).
  cmp       dword [0x00A95EDC], 0    # bank
  jne       already_open
  mov       ecx, 0x00A962E8      # tool shop, per slot
check_shop_open:
  cmp       dword [ecx], 0
  jne       already_open
  add       ecx, 4
  cmp       ecx, 0x00A962F8
  jb        check_shop_open
  mov       ecx, 0x00A960C8      # tekker, per slot
check_tekker_open:
  cmp       dword [ecx], 0
  jne       already_open
  add       ecx, 4
  cmp       ecx, 0x00A960D8
  jb        check_tekker_open

  cmp       dword [esi + 0x18], 0    # tool shop buffer needed?
  je        buffer_done
  cmp       byte [0x006DCBAC], 0x68  # buffer guard not installed yet?
  jne       buffer_guard_done
  call      install_buffer_guard
buffer_guard_done:
  cmp       dword [0x00A96388], 0
  jne       buffer_done
  mov       eax, 0x006DCBAC          # allocate the tool shop item list buffer
  call      eax
  cmp       dword [0x00A96388], 0
  je        no_buffer
buffer_done:

  mov       edx, [esi + 0x14]
  mov       word [edx], 0x0006       # accept this counter's reply in the field too

  mov       eax, [0x00A96338]        # counter-window text resource (city-only)
  test      eax, eax
  jnz       have_text
  mov       eax, 0x006DBEAC          # load it (uses the client language)
  call      eax
have_text:
  cmp       byte [0x006DBEAC], 0xA1  # text resource guard not installed yet?
  jne       text_guard_done
  call      install_text_guard
text_guard_done:

  mov       edx, [esi + 8]
  mov       eax, [esi + 0x0C]
  cmp       [edx], eax               # update hook not installed yet?
  jne       hook_done
  call      install_update_hook
hook_done:

  mov       edx, [esi + 8]
  mov       edx, [edx]               # our hook's memory (= its update_start)
  add       edx, view_slot - update_start
  xor       eax, eax
  cmp       edx, 0x00909260
  jb        store_index              # slot below the preset table: no index (fallback)
  mov       eax, edx
  sub       eax, 0x00909260
  add       eax, 23
  push      edx
  xor       edx, edx
  mov       ecx, 24
  div       ecx                      # eax = index of the first whole 24-byte entry inside view_slot
  pop       edx
store_index:
  mov       ecx, [esi + 8]
  mov       ecx, [ecx]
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
  mov       eax, [esi]               # this counter's create(player)
  call      eax
  add       esp, 4
  xor       eax, eax
  jmp       done

already_open:
  mov       eax, 1
  jmp       done
no_player:
  mov       eax, 2
  jmp       done
no_buffer:
  mov       eax, 3
  jmp       done
bad_which:
  mov       eax, 4
done:
  pop       edi
  pop       esi
  pop       ebx
  ret

# esi = this counter's parameters. Fills in the template's per-counter fields, then installs a copy of it as the
# menu's vtable slot 9.
install_update_hook:
  pop       ecx
  push      0                        # write the address (vtable slot), not a call opcode
  push      dword [esi + 8]          # this menu's vtable slot 9 (update)
  push      update_end - update_start
  call      update_end
update_start:  # [thiscall](CounterMenu* this @ ecx) -> void
  push      ebx
  call      tpl_here
tpl_here:
  pop       ebx                      # ebx = address of tpl_here in the installed copy
  push      ecx
  mov       eax, ebx
  add       eax, tpl_orig - tpl_here
  mov       eax, [eax]
  call      eax                      # original update (ecx = menu)
  pop       ecx
  push      eax
  cmp       dword [0x00AAFC9C], 0    # scene: 0 = Pioneer 2 / Lab, where the counter camera is right
  je        update_done
  push      esi
  push      edi
  mov       esi, ebx
  add       esi, view_index - tpl_here
  mov       eax, [esi]               # preset index of our view slot (0 = none)
  test      eax, eax
  jnz       freeze_camera
  cmp       byte [0x00A489F4], 9     # fallback: leave the fixed counter shot
  jne       unhide_start
  mov       byte [0x00A489F4], 0
  jmp       unhide_start
freeze_camera:
  mov       edx, ebx
  add       edx, tpl_cam - tpl_here
  mov       edx, [edx]               # this menu's camera task offset
  mov       edi, [ecx + edx]         # camera task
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
  pop       ebx
  ret
tpl_orig:
  .data     0                        # original update, filled in before the copy
tpl_cam:
  .data     0                        # camera task offset in the menu, filled in before the copy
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
  mov       edx, [esp]               # the template (update_start), about to be copied
  add       edx, tpl_orig - update_start
  mov       eax, [esi + 0x0C]
  mov       [edx], eax               # tpl_orig
  mov       eax, [esi + 0x10]
  mov       [edx + 4], eax           # tpl_cam (follows tpl_orig)
  push      ecx
  jmp       write_call_to_code

install_buffer_guard:
  pop       ecx
  push      -5                       # write a jmp over 5 bytes
  push      0x006DCBAC               # city setup: allocate the tool shop item list buffer
  push      buffer_guard_end - buffer_guard_start
  call      buffer_guard_end
buffer_guard_start:
  cmp       dword [0x00A96388], 0
  jne       buffer_guard_skip        # already allocated (by us, in the field): keep it
  push      0x00000168               # the instruction the jmp replaced
  push      0x006DCBB1
  ret                                # continue the original routine
buffer_guard_skip:
  ret
buffer_guard_end:
  push      ecx
  jmp       write_call_to_code

install_text_guard:
  pop       ecx
  push      -5                       # write a jmp over 5 bytes
  push      0x006DBEAC               # city setup: load counter-window text resource
  push      text_guard_end - text_guard_start
  call      text_guard_end
text_guard_start:
  cmp       dword [0x00A96338], 0
  jne       text_guard_skip          # already loaded (by us, in the field): keep it
  mov       eax, [0x00A962BC]        # the instruction the jmp replaced
  push      0x006DBEB1
  ret                                # continue the original routine
text_guard_skip:
  ret
text_guard_end:
  push      ecx
  jmp       write_call_to_code

write_call_to_code:
  .include  WriteCallToCode
