.meta visibility="all"
.meta name="Solo quest return"
.meta description="One Person: after a\nquest, go to a new\ngame, not the lobby"

# Corellia: this patch changes nothing in the client. It exists so players can turn the server's One Person quest
# return on and off from the Patches menu; the server checks whether the account has it enabled (see
# solo_quest_return_enabled in ReceiveCommands.cc and SoloQuestReturnToGame in config.example.json).

.versions 50YJ 59NJ 59NL

entry_ptr:
reloc0:
  .data     start
start:
  .include  WriteCodeBlocks

  .data     0x00000000
  .data     0x00000000
