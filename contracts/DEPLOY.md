# Deploying SafeDox.sol to Sepolia (via Remix)

This matches the toolchain your docs specify (Remix IDE + MetaMask + Sepolia faucet).

## 1. Get a MetaMask wallet + free Sepolia ETH
1. Install the [MetaMask](https://metamask.io) browser extension if you don't have it.
2. Create/select an account, switch the network to **Sepolia test network**
   (enable "Show test networks" in Settings → Advanced if it's hidden).
3. Copy that account's address and request free test ETH from a faucet, e.g.
   https://sepoliafaucet.com or https://www.alchemy.com/faucets/ethereum-sepolia
4. **This MetaMask account will be your backend's "relayer" wallet** — the
   one that pays gas for every SafeDox operation. Export its private key
   (MetaMask → Account details → Show private key) and keep it for your
   `backend/.env` file. Do NOT use a wallet that holds real money.

## 2. Compile & deploy in Remix
1. Go to https://remix.ethereum.org
2. Create a new file `SafeDox.sol` and paste in the contents of
   `contracts/SafeDox.sol` from this repo.
3. Open the **Solidity Compiler** tab, select compiler version `0.8.19` (or
   any `0.8.x`), and click **Compile SafeDox.sol**.
4. Open the **Deploy & Run Transactions** tab:
   - Environment: **Injected Provider - MetaMask** (this connects Remix to
     your MetaMask wallet and the Sepolia network you selected).
   - Contract: `SafeDox`.
   - Constructor argument `_relayer`: paste the **same address** as the
     MetaMask account you're deploying from (so it becomes its own relayer),
     or `0x0000000000000000000000000000000000000000` to default to the
     deployer address automatically.
   - Click **Deploy** and confirm the transaction in the MetaMask popup.
5. Once mined, copy the deployed **contract address** from the "Deployed
   Contracts" section in Remix — you'll need it for `backend/.env`
   (`CONTRACT_ADDRESS`).

## 3. Get the ABI for the backend
This repo already includes a compiled ABI at `contracts/SafeDox_ABI.json`
(generated from the exact source in `SafeDox.sol` — see `contracts/compile.js`
if you ever need to regenerate it after editing the contract). The backend
reads this file directly; you don't need to copy anything from Remix for
this step. If you do modify the contract, re-run:

```bash
cd contracts
node compile.js
```

## 4. Get an RPC endpoint
Sign up for a free account at [Alchemy](https://www.alchemy.com) or
[Infura](https://www.infura.io), create a Sepolia app, and copy its HTTPS
RPC URL — this goes in `backend/.env` as `SEPOLIA_RPC_URL`.

## 5. Fill in backend/.env
```
PINATA_JWT=<from Pinata>
SEPOLIA_RPC_URL=<from Alchemy/Infura>
CONTRACT_ADDRESS=<from step 2>
RELAYER_PRIVATE_KEY=<from step 1>
```

## 6. Verify it's wired up correctly
```bash
cd backend
pip install -r requirements.txt --break-system-packages
python3 -c "from blockchain_service import get_chain; c = get_chain(); print('Connected OK. Relayer:', c.relayer_account.address)"
```
If this prints your relayer address without an error, the backend can talk
to your deployed contract.
