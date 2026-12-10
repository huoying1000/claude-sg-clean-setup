## 变更说明

请简述本次 PR 修改了什么、解决了什么问题：

- 

## 自查清单

- [ ] **脱敏自查**：未包含任何真实 VPS IP、静态 ISP 账密、Trojan 密码或私钥文件
- [ ] **模板完整性**：未修改 `configs/clash-verge-sg.template.yaml` 中的 `<VPS_IP>` / `<TROJAN_PASSWORD>` 占位符
- [ ] **文档与 Skill 同步**：如涉及流程或避坑榜变更，已同步更新 `docs/` 与 `.agents/skills/claude-sg-setup/`
- [ ] **脚本校验**：如修改了 Shell 脚本，已通过 `bash -n scripts/vps-deploy-singbox.sh`
