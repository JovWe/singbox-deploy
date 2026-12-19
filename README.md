# singbox-deploy

> sing-box 部署 / 管理脚本（对标 [FSCarmen](https://github.com/fscarmen) 的 sing-box 脚本，协议覆盖更全）

一个用于在 Linux 服务器上快速部署、配置与管理多协议代理的脚本项目：**4 内核 / 7 协议 / 4 进程**，裸机 systemd 单用户自用。

## 目标

- 提供一键式部署 / 升级 / 卸载体验
- 覆盖常见落地形态（协议、传输、TLS、订阅）
- 与 FSCarmen 脚本对照，追求更清晰的结构、更少的交互步骤、更稳的幂等部署

## 状态

✅ **M2+M3（7 协议完整可部署版）**：

- [x] 主脚本 `singbox-deploy.sh`（install / status / share / uninstall / update / gen-config 子命令）
- [x] 7 协议配置生成：
  - ① VLESS+REALITY(Vision)　② VLESS+XHTTP(REALITY)　③ VLESS-Encryption(mlkem768)　（**Xray**）
  - ④ Hysteria2　⑤ TUIC v5　（**sing-box**）
  - ⑥ Juicity　（**juicity-server**）
  - ⑦ Mieru / mita　（**mita**）
- [x] 二进制自动下载（amd64 / arm64 自动识别，Xray / sing-box / juicity / mita 官方 GitHub Release）
- [x] 4 个 systemd 服务（xray / singbox / juicity / mita），`enable --now`、`Restart=on-failure`、`LimitNOFILE=65535`
- [x] 真实密钥生成：REALITY（`xray x25519`）、VLESS-Encryption（`xray vlessenc`）、自签证书（openssl）
- [x] 防火墙（ufw / firewalld 自动，缺失则跳过并提示）
- [x] 分享页 HTML（7 张节点卡，`qrencode` 存在则内联二维码）
- [x] 幂等 install / uninstall / update；参数集中管理 `config.conf`

> 本机（macOS / 非 root）只做 `gen-config`（配置渲染 + 静态校验 + 分享页），**不安装二进制、不改系统、不启动服务**。`install` 等面向 Linux root 真机。

## 目录结构

```
.
├── singbox-deploy.sh     # 主脚本（install/status/share/uninstall/update/gen-config）
├── config.conf           # 端口 / 路径 / 伪装目标等集中配置
├── README.md
├── LICENSE
└── build/                # gen-config 渲染产物（git 忽略，含运行时凭据）
    ├── xray/config.json      # ①②③
    ├── singbox/config.json   # ④⑤
    ├── juicity/config.json   # ⑥
    ├── mita/config.json      # ⑦
    └── share/index.html      # 7 卡分享页
```

真机安装后的布局：

```
/opt/singbox-deploy/bin/        xray  sing-box  juicity-server  mita
/etc/singbox-deploy/
  ├─ xray/config.json           ①②③
  ├─ singbox/config.json        ④⑤
  ├─ juicity/config.json        ⑥
  ├─ mita/server_config.json    ⑦
  ├─ certs/                     自签证书（600）
  └─ credentials.env            凭据（600）
/etc/singbox-deploy/share/index.html   7 卡分享页
/etc/systemd/system/           xray.service singbox.service juicity.service mita.service
```

## 使用

```bash
# 0) 仅生成配置 + 分享页（本机可跑，无需 root、无需内核二进制）
bash singbox-deploy.sh gen-config
#   产出 build/{xray,singbox,juicity,mita}/config.json 与 build/share/index.html，均通过 jq 校验

# 1) 安装（Linux / root 真机；自动下载 4 个内核二进制）
sudo bash singbox-deploy.sh install

# 2) 查看 4 个服务状态与 7 协议端口
sudo bash singbox-deploy.sh status

# 3) 重新生成 / 打印各协议分享链接与本地 HTML 分享页
sudo bash singbox-deploy.sh share

# 4) 卸载并清理（停用并删除 4 个服务、配置、证书）
sudo bash singbox-deploy.sh uninstall

# 5) 更新内核二进制并重启服务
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
| ⑥ | Juicity | juicity-server | 20002/UDP | `PORT_JUICITY` |
| ⑦ | Mieru (mita) | mita | 20003/TCP · 20004/UDP | `PORT_MITA_TCP` / `PORT_MITA_UDP` |

## 证书与凭据

- ①②③ 用 **REALITY**（免证书，install 时 `xray x25519` 生成密钥对）；③ 另用 `xray vlessenc` 生成 VLESS-Encryption 串。
- ④⑤⑥ 用 **自签证书**（install 时 openssl 生成，客户端 insecure / 证书 pin）。
- ⑦ Mieru 免证书，靠用户名+密码；注意两端时钟差 < 4 分钟。
- 所有 UUID / 密码均在**运行时随机生成**，写入 `/etc/singbox-deploy/credentials.env`（权限 600）。脚本内**无任何硬编码口令**。`gen-config` 下密钥/证书为占位，`install` 下为真值。

## 分享链接 scheme

`vless://`（①②③）、`hysteria2://`（④）、`tuic://`（⑤）、`juicity://`（⑥）、Mieru 无标准 URI（分享页给出 name/password/host/port 文本，需客户端手动填写）。

## 已知需真机微调处

- `juicity-server` 运行子命令假定为 `juicity-server run -c <config>`；juicity 配置中 `users` 采用任务书规定的数组形式 `[{uuid,password}]`（部分版本可能要求 map 形式 `{<uuid>: <password>}`），`certificate`/`private_key` 使用 PEM 文本。真机若报错请按 juicity 当前 schema 调整。
- `mita` 采用 `mita apply config <file>` 后 systemd `mita run`。
- 各内核下载资产名 / URL 以官方 Release 为准；若上游改名需同步调整 `download_*` 函数。

## 参考

- sing-box 官方文档：https://sing-box.sagernet.org/
- Xray-core：https://github.com/XTLS/Xray-core
- juicity：https://github.com/juicity/juicity
- mieru / mita：https://github.com/enfein/mieru
- FSCarmen 的 sing-box 脚本：https://github.com/fscarmen

## License

本项目基于 **GNU General Public License v3.0（GPL-3.0）** 开源，与对标项目
[FSCarmen/sing-box](https://github.com/fscarmen/sing-box) 保持一致。

Copyright (C) 2026 JovWe

完整条款见 [LICENSE](LICENSE)。分发本软件或其衍生作品时，须同样以 GPL-3.0
发布并提供对应源代码。
