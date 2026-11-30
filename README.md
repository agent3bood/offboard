# Offboard

**You revoked a contractor’s access on Ethereum. Their key can still raise your vault’s deposit cap on Base.**

*Reactive Omni Buildathon · Set It and Forget It · Project proposal*

Choose once which vaults follow your team’s role removals. When a contractor leaves, revoke their role through your usual Safe multisig and close the tab. Reactive enforces that decision on each enrolled vault.

Aave’s Guardian retired its temporary `POOL_ADMIN` role on Linea and Sonic. Each chain’s Safe had to act separately. Celo kept the role because it had just undergone a network migration. [Aave’s decision](https://governance.aave.com/t/technical-maintenance-proposals/15274/75) · [Execution report](https://governance.aave.com/t/technical-maintenance-proposals/15274?page=4#post_76)

## Try the retired key

In the proposed demo, an operator changes the deposit cap on three testnet vaults. The owner revokes the role once through the team’s access manager on Ethereum Sepolia. The same operator tries again.

| Vault | Before | Expected after both callbacks land |
|---|---|---|
| Base Sepolia · enrolled | Cap changes | Rejected for missing role |
| Unichain Sepolia · enrolled | Cap changes | Rejected for missing role |
| Ethereum Sepolia · exempt pilot vault | Cap changes | Cap changes |

On Lasna, Offboard listens for the access manager’s `RoleRevoked` event and selects the vaults enrolled for that role. Each destination adapter authenticates the callback and can only revoke the configured role. The old key retains access to an enrolled vault until its funded callback succeeds. [Reactive callback model](https://dev.reactive.network/callback-contracts)

The two-minute demo will trace the Safe transaction, the Lasna reaction, both callbacks and all three attempts. The public open-source repo will link the deployed addresses and explorer receipts. [Buildathon rules](https://blog.reactive.network/reactive-omni-buildathon-thirty-days-to-find-out-what-one-second-buys/)
