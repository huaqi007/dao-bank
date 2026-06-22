# DAO Bank 治理系统

基于 Foundry + OpenZeppelin Governor 框架实现的 DAO 金库治理系统。代币持有者通过提案、投票民主决策 Bank 合约资金的使用。

## 系统架构

```
用户 (Buyers)
   │ ETH → buy() → 获得 VOTE 代币
   │        └── ETH 自动转入 Bank
   ▼
代币持有者 (Voters)
   │ delegate / propose / vote
   ▼
Gov (治理合约)
  GovernorCountingSimple  - 支持/反对/弃权
  GovernorVotes           - 投票权重来自 VoteToken
  GovernorVotesQuorumFraction - 法定人数 = 总供应量 %
  GovernorTimelockControl - 执行前强制时间锁延迟
  GovernorSettings        - 可配置投票延迟/周期/门槛
   │ proposer / executor
   ▼
TimelockController (时间锁)
  提案通过后 → 排队 → minDelay 后 → 执行
  持有 Bank 的 Owner 权限
   │ onlyOwner → withdraw()
   ▼
Bank (金库合约)
  receive()  - 接收 ETH
  withdraw() - 提取资金 (仅 Owner)
```

### 权限流转链

```
代币投票 → Gov 提案通过 → TimelockController 排队执行 → Bank.withdraw()
```

- `Bank.owner()` = TimelockController
- TimelockController 的 Proposer/Executor/Canceller = Gov
- Gov 的投票权来源 = VoteToken (ERC20Votes)

## 合约说明

### VoteToken.sol

可计票的 ERC20 治理代币，支持 ETH 购买：

| 继承 | 功能 |
|------|------|
| `ERC20` | 标准代币转账、授权 |
| `ERC20Permit` | 无 Gas 离线签名授权 (EIP-2612) |
| `ERC20Votes` | 投票委托、历史投票权重快照 |

关键机制：
- 持有者必须调用 `delegate(address)` 委托投票权（可委托给自己）
- 投票权重 = 委托的代币数量，每次转账自动调整
- `getPastVotes(account, blockNumber)` 历史快照查询，防止闪电贷攻击

**代币购买 (`buy()`)：**

```solidity
// 部署者一次性配置销售参数
token.setSaleConfig(bankAddress, 1000e18);  // 1000 代币 / ETH

// 部署者向代币合约转入销售储备
token.transfer(address(token), 500_000e18);

// 用户用 ETH 购买代币 → ETH 自动进入 Bank 金库
token.buy{value: 1 ether}();  // 获得 1000 VOTE，1 ETH 进入金库
```

购买流程形成资金闭环：`用户 ETH → 代币销售 → Bank 金库 → DAO 治理分配`。

### Bank.sol

ETH 金库合约：

```solidity
receive()              // 接收 ETH
withdraw(to, amount)   // 提取资金 — 仅 Owner
getBalance()           // 查询余额
```

- 继承 `Ownable`，owner 为 TimelockController
- 任何非 Owner 调用 `withdraw()` 都会 revert
- Gov 合约本身也无法直接提款，必须通过完整提案→投票→执行流程

### Gov.sol

DAO 治理核心，组合 5 个 OZ Governor 扩展：

| 扩展 | 作用 | 配置 |
|------|------|------|
| `GovernorCountingSimple` | For / Against / Abstain 投票 | 0=反对, 1=支持, 2=弃权 |
| `GovernorVotes` | 从 VoteToken 读取投票权重 | 区块号时钟 |
| `GovernorVotesQuorumFraction` | 法定人数 = 总供应量 × N% | 默认 4% |
| `GovernorTimelockControl` | 执行前强制排队等待 | minDelay 后执行 |
| `GovernorSettings` | 可治理参数 | delay/period/threshold |

## 完整治理流程

```
1. 委托投票权
   持有者调用 VoteToken.delegate(address)
   → 激活投票权重记录

2. 发起提案
   达到提案门槛的持有者调用 Gov.propose()
   → 传入目标合约(Bank)、方法(withdraw)、参数(to, amount)
   → 状态: Pending

3. 投票期
   经过 votingDelay 后进入 Active
   → 持有者投票: 0=反对, 1=支持, 2=弃权
   → 持续 votingPeriod

4. 投票结束
   ├─ 支持 > 反对 且 达到法定人数 → Succeeded
   └─ 否则 → Defeated

5. 排队 (Queue)
   调用 Gov.queue() → 进入 TimelockController
   → 状态: Queued，等待 minDelay

6. 执行 (Execute)
   minDelay 过后，调用 Gov.execute()
   → TimelockController 以 Owner 身份执行 Bank.withdraw()
   → 资金到账，状态: Executed
```

### 提案状态机

```
Pending → Active → Succeeded → Queued → Executed
  │         │         │
  │         │         └── Defeated (票数不足/法定人数不够)
  │         └── Canceled (提案人在投票前取消)
  └── Canceled
```

## 测试覆盖

| 测试用例 | 验证内容 |
|----------|---------|
| `test_InitialState` | 部署后各合约初始参数正确性 |
| `test_DelegationAndVotingPower` | 代币委托后投票权 = 代币余额 |
| `test_BankWithdrawUnauthorized_Revert` | 非 Owner 提款被拒绝 |
| `test_BankWithdrawInsufficientBalance_Revert` | 余额不足提款被拒绝 |
| `test_FullProposalFlow_WithdrawFromBank` | **端到端**：提案→投票→排队→执行→资金验证 |
| `test_ProposalDefeated_NotEnoughForVotes` | 反对票多于赞成票 → Defeated |
| `test_ProposalDefeated_QuorumNotReached` | 投票人数不足法定门槛 → Defeated |
| `test_VoteAbstain` | 弃权票计入法定人数，不影响赞成/反对比 |
| `test_MultipleProposals` | 多提案 ID 独立递增 |
| `test_ProposalCreation_InsufficientTokens_Revert` | 代币不足无法创建提案 |
| `test_DoubleVote_Revert` | 同一地址重复投票被拒绝 |
| `test_BuyTokens` | ETH 购买代币：金额、到账、ETH 转入 Bank |
| `test_BuyTokens_ThenDelegate` | 购买后代币委托 → 投票权激活 |
| `test_BuyTokens_ZeroETH_Revert` | 0 ETH 购买被拒绝 |
| `test_BuyTokens_InsufficientReserve_Revert` | 购买量超过销售储备被拒绝 |

## 快速开始

### 前置条件

- [Foundry](https://book.getfoundry.sh/getting-started/installation) >= 1.7.0

### 编译

```bash
cd dao-bank
forge build
```

### 测试

```bash
forge test -vvv                          # 全部测试
forge test --match-test test_FullProposalFlow_WithdrawFromBank -vvvv  # 完整流程
forge test --gas-report                  # Gas 报告
```

### 部署

```bash
# 本地测试网
forge script script/DeployDaoBank.s.sol --broadcast --rpc-url http://localhost:8545

# Sepolia 测试网
forge script script/DeployDaoBank.s.sol --broadcast --rpc-url sepolia --verify
```

### 部署参数

| 参数 | 默认值 | 说明 |
|------|--------|------|
| 初始代币供应量 | 1,000,000 VOTE | 全部铸造给部署者 |
| 投票延迟 | 7200 区块 (~1天) | 提案创建到投票开始的缓冲 |
| 投票周期 | 50400 区块 (~1周) | 投票持续时长 |
| 提案门槛 | 10,000 VOTE | 发起提案最低持币量 |
| 法定人数 | 4% | 最低投票参与率 |
| Timelock 延迟 | 2 天 | 通过后到执行的强制等待 |
| 代币价格 | 1000 VOTE / ETH | `setSaleConfig()` 中配置 |

## 安全设计

1. **时间锁**：提案通过后必须等待 minDelay，给持币者反应时间
2. **投票权重快照**：使用 `getPastVotes()` 在提案创建时快照，防止闪电贷攻击
3. **权限最小化**：Bank 的 Owner 是 TimelockController，Gov 无法绕过投票直接提款
4. **角色分离**：Proposer / Executor / Canceller 三角色授予 Gov，部署者收回全部
5. **法定人数**：防止少数大户在低参与度下通过提案

## 项目结构

```
dao-bank/
├── foundry.toml              # Foundry 配置
├── src/
│   ├── VoteToken.sol         # 治理代币 (ERC20 + ERC20Votes)
│   ├── Bank.sol              # ETH 金库 (Ownable)
│   └── Gov.sol               # DAO 治理 (Governor 全家桶)
├── test/
│   └── DaoBank.t.sol         # 15 个集成测试
├── script/
│   └── DeployDaoBank.s.sol   # 部署脚本
└── lib/
    ├── forge-std/            # Foundry 标准库
    └── openzeppelin-contracts/  # OZ v5.2.0
```

## License

MIT
