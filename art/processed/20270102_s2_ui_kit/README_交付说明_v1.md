# S2.1 全新 UI kit 归档交付说明 v1（2027-01-02）

> 纯 PIL 程序化绘制（seed=42），无外部图片 / 无 AI 重画。工程线从 `project/godot/assets/ui_s2/kit_manifest.json` 读取尺寸与 9-slice margin。

## 文件清单与 sha256

| 文件 | 尺寸 | 切片 | sha256 |
|---|---|---|---|
| panel_frame.png | 64x64 | nine m22 | `b65040e1dc6364ea57e419aa1583c3a780bc13a1bab2a1098b601bbdf1d1a649` |
| panel_inset.png | 48x48 | nine m14 | `cf9f01a6ec6f2b35cf2bbc14e303c20aef1b4f81ec18e9fa91a2c932edff03ed` |
| btn_primary_normal.png | 48x36 | nine m14 | `9da28e0076568538bb0ebf5fe56385f1d603bc7657180530ed53de25181b2bd7` |
| btn_primary_hover.png | 48x36 | nine m14 | `09dc1a78dec25f3cbd2865b7eae7ee298ce339de5c19ced885e1a59c1502f9cc` |
| btn_primary_pressed.png | 48x36 | nine m14 | `faa612a1e1ba8f941e842cf9323fe01bc56ce51d129c00087948328e583b4529` |
| btn_primary_disabled.png | 48x36 | nine m14 | `4c6ca738c4bf92c1472a858767fe5f9a3f143c9099d57cf40a06a5212e5ac88f` |
| btn_secondary_normal.png | 48x36 | nine m14 | `f8373d437a94e0cec3e35a0d0c69781c4b4d5f59ebd98c4effb6b53234bb1872` |
| btn_secondary_hover.png | 48x36 | nine m14 | `291ea3ec7e9a5a68887849d0dc37bb3911e9ad6ee156b7824de6a449611cd5b6` |
| btn_secondary_pressed.png | 48x36 | nine m14 | `fe0731971eae1cea5fb9ae85adbc3b4f1f284a3a85fc7178d8cfbc11025c97c6` |
| btn_secondary_disabled.png | 48x36 | nine m14 | `1b2347ff73e19856ca54a78b92f92379b6fe7807fb149f3727ef14b598dca90e` |
| btn_danger_normal.png | 48x36 | nine m14 | `a7270cb9b53e8bf736262e8dd999b660b07d809b5598655c57babfbdf12b6740` |
| btn_danger_hover.png | 48x36 | nine m14 | `196786b45dd4dbf72111ce04510fb9411890ae8fdbb00c6ffbc42f9730b219fb` |
| btn_danger_pressed.png | 48x36 | nine m14 | `1eaa8eb3d244521bf93cb146fcab743d5542ab3e5beea0637386ef36c40b4bdd` |
| tab_active.png | 48x32 | nine m12 | `b95fdfb27f4a89e9a782a5443727d2fb9e56abb63f028841fb40a04591a9a773` |
| tab_inactive.png | 48x32 | nine m12 | `e0ff64acf9e7cbb79460a446816be256cbbc289381688523e49ca5f9575f3595` |
| bar_track.png | 32x18 | nine m8 | `e81273c6cbdf307d7cf11b0044e6e6da9054fcc408064d416d0828331165a189` |
| bar_fill.png | 32x18 | nine m8 | `bb4060c23d18d143b4a60e5b3b42c9f26780e3ed69311077d7f8342cd6536884` |
| slot.png | 64x64 | nine m16 | `6d93c1dea6347eefee22bb7044e33fd1278f39bedcb4bd93b1a3ed40fa099247` |
| slot_selected.png | 64x64 | nine m16 | `0d110b2f80d76e97a3f25b7ab25fc6de1737445c84c9c2c3df1b3b285848b112` |
| chip.png | 32x24 | nine m10 | `7e70fe92f4f5b0fb3b52c3d03973fb13f54b6627435d3beda9a55b9cd1aaa3ab` |
| header_strip.png | 64x28 | nine m10 | `bfae12095702a58c15b42cfe84259ff72a681f2fcccf4525759ecb035f15dc00` |
| fab_ring.png | 96x96 | full m0 | `6b8dfcdb08ea245fe3a692df024ba2c6def76517aea08b237c8b592326ac5390` |
| fab_hover.png | 96x96 | full m0 | `dc896a72ed193127e88656a4c8d40a81240961a281d1443f36c0048b022b8c49` |
| emblem.png | 256x256 | full m0 | `01bb815171c8f140e0f84bfffeec2f416ad38919f6af80be67e25686817995e1` |
| glow_soft.png | 128x128 | full m0 | `1e4243765b95d10d353eb7228ed1b94e910977e4dc9fdfda75d04edd3418f2f4` |
| vignette.png | 320x180 | full m0 | `86df81373d673ace43bce1cefef67341cf8959473ee5e55f25e5966e58200f0a` |
| ashland_icon_256.png | 256² / 多尺寸 | full | `8bb710195be6f0d0a339e3046fff8605b31c85cac4abc38482b91fdbfa706113` |
| ashland.ico | 256² / 多尺寸 | full | `0c086a049b3bf3e50d0b26d9755db96c18873cf51bd607142b27394ee164b304` |

## 落盘位置
- 运行时素材：`project/godot/assets/ui_s2/`（PNG + kit_manifest.json）
- 启动器图标：`project/launcher/ashland.ico`、`ashland_icon_256.png`
- 归档：本目录（PNG 副本 + manifest + contact_sheet.jpg）

## 说明
- `bar_fill` 为白/亮灰渐变，不带色，由代码 modulate 按四值着色。
- 旧 `assets/jintu/ui/` 未改动；本 kit 为全新 `ui_s2/` 命名空间。