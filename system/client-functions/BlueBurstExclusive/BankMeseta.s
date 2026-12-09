# Corellia: raises the bank's Meseta limit WITHOUT changing the number of bank slots (BankSize changes both).

# The client caps a deposit at (limit - Meseta already in the bank), so raising BBMaxBankMeseta in config.json alone
# changes nothing: the client never sends a deposit that would go over 999999. This patch changes that one constant,
# the same instruction BankSize patches for its Meseta limit. On-hand Meseta stays capped at 999999, so a single
# deposit or withdrawal is still at most 999999; the bank total can grow past it over several deposits.

# Keep the value below equal to BBMaxBankMeseta in config.json, and list this patch in BBRequiredPatches so every
# client has it. (An unpatched client would only refuse deposits past 999999; the server enforces the real limit.)
# It is hidden from the Patches menu on purpose: either everyone has it or no one does.

.meta name="Bank Meseta"
.meta description=""

.versions 50YJ 59NJ 59NL

entry_ptr:
reloc0:
  .data   start

start:
  .include WriteCodeBlocks

  .data    <VERS 0x006C38C6 0x006C9A66 0x006C9A22>
  .data    4
  .data    999999999  # max bank Meseta; must match BBMaxBankMeseta (at most 2147483647: the client compares signed)

  .data    0
  .data    0
