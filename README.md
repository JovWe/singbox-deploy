# singbox-deploy

> sing-box 部署 / 管理脚本（对标 [FSCarmen](https://github.com/fscarmen) 的 sing-box 脚本）

一个用于在 Linux 服务器上快速部署、配置与管理 [sing-box](https://github.com/SagerNet/sing-box) 的脚本项目。

## 目标

- 提供一键式部署 / 升级 / 卸载体验
- 覆盖常见落地形态（协议、传输、TLS、订阅）
- 与 FSCarmen 脚本对照，追求更清晰的结构、更少的交互步骤、更稳的幂等部署

## 状态

🚧 **M1（骨架 + 主线五协议配置生成）**：

- [x] 部署脚本骨架 `singbox-deploy.sh`（安装 / 状态 / 分享 / 卸载 / 更新 / 生成配置 子命令）
- [x] 五协议配置生成：① VLESS+REALITY(Vision) ② VLESS+XHTTP(REALITY) ③ VLESS-Encryption(mlkem768)（Xray）
      ④ Hysteria2 ⑤ TUIC v5（sing-box）
- [x] 参数集中管理 `config.conf`
- [ ] M2：⑥ Juicity / ⑦ Mieru
- [ ] 分享页 HTML / 二维码 / 真机安装全链路

> M1 范围内，本机只做**配置生成 + 静态校验**，不安装任何二进制、不修改系统、不启动服务。

## 目录结构

```
.
├── singbox-deploy.sh     # 主脚本（install/status/share/uninstall/update/gen-config）
├── config.conf           # 端口 / 路径 / 伪装目标等集中配置
├── README.md
├── LICENSE
└── build/                # gen-config 渲染产物（git 忽略，含运行时凭据）
    ├── xray/config.json
    └── singbox/config.json
```

## 使用

```bash
# 0) 仅生成配置（本机可跑，无需 root、无需内核二进制）——M1 主要入口
bash singbox-deploy.sh gen-config
#   产出 build/xray/config.json（①②③）与 build/singbox/config.json（④⑤），均已通过 jq 校验

# 1) 安装（Linux / root 真机；需先把 xray、sing-box 二进制放到 $BIN_DIR 或 PATH）
sudo bash singbox-deploy.sh install

# 2) 查看服务状态与端口
sudo bash singbox-deploy.sh status

# 3) 查看各协议分享链接
sudo bash singbox-deploy.sh share

# 4) 卸载并清理
sudo bash singbox-deploy.sh uninstall

# 5) 更新内核二进制并重启
sudo bash singbox-deploy.sh update

# 帮助
bash singbox-deploy.sh help
```

端口与参数在 `config.conf` 中集中定义，改一处即可全局生效：

| # | 协议 | 内核 | 端口 | 变量 |
|---|------|------|------|------|
| ① | VLESS + REALITY (Vision) | Xray | 443/TCP | `PORT_REALITY` |
| ② | VLESS + XHTTP (REALITY) | Xray | 8443/TCP | `PORT_XHTTP` |
| ③ | VLESS-Encryption (mlkem768) | Xray | 9443/TCP | `PORT_VLESSENC` |
| ④ | Hysteria2 | sing-box | 20000/UDP | `PORT_HY2` |
| ⑤ | TUIC v5 | sing-box | 20001/UDP | `PORT_TUIC` |

证书策略：①②③ 用 REALITY（免证书，install 时 `xray x25519` 生成密钥）；④⑤ 用自签证书
（install 时 openssl 生成）。`gen-config` 下密钥/证书为占位，`install` 下为真值。

## 参考

- sing-box 官方文档：https://sing-box.sagernet.org/
- FSCarmen 的 sing-box 脚本：https://github.com/fscarmen

## License

本项目基于 **GNU General Public License v3.0（GPL-3.0）** 开源，与对标项目
[FSCarmen/sing-box](https://github.com/fscarmen/sing-box) 保持一致。

Copyright (C) 2026 JovWe

完整条款见 [LICENSE](LICENSE)。分发本软件或其衍生作品时，须同样以 GPL-3.0
发布并提供对应源代码。
