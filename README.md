# 📷 IslandCam — 灵动岛创意相机

> HarmonyOS 5.0 原生应用 · 把 Dynamic Island 变成一台复古拍立得

[![HarmonyOS](https://img.shields.io/badge/HarmonyOS-5.0-blue)](https://developer.huawei.com/consumer/cn/harmonyos/)
[![License](https://img.shields.io/badge/license-MIT-green)](./LICENSE)
[![API](https://img.shields.io/badge/API%20Level-12-orange)]()

<br>

<div align="center">
  <img src="entry/src/main/resources/base/media/app_icon.png" width="120" />
</div>

---

## ✨ 特性

| 功能 | 说明 |
|------|------|
| 🏝️ **灵动岛交互** | 下拉展开相机卡片，上滑收起，拖拽切换模式 |
| 🎞️ **拍立得显影** | 拍摄后 3 秒渐进式显影动画，模拟真实宝丽来 |
| 🎨 **胶片滤镜** | 内置多款复古胶片模拟预设 |
| 💧 **水印定制** | 可自定义时间戳、签名等拍立得边框水印 |
| 📐 **多款相框** | 多种宝丽来风格相框可选 |
| 📸 **引导式启动** | 首次启动动画引导，降低上手门槛 |

## 🎬 预览

| 收起态 | 展开态 | 拍立得 |
|--------|--------|--------|
| 灵动岛小胶囊 | 相机控制面板 | 显影动画卡片 |

## 🏗️ 项目结构

```
IslandCam/
├── AppScope/                  # 应用全局配置
├── entry/
│   └── src/main/ets/
│       ├── entryability/      # Ability 入口
│       ├── common/            # 常量 / 枚举
│       │   └── Constants.ets  # 灵动岛尺寸、配色、动画参数
│       ├── components/        # UI 组件
│       │   ├── DynamicIsland.ets         # 灵动岛核心交互
│       │   ├── PullRope.ets             # 下拉牵引绳动画
│       │   ├── IslandCamDialog.ets      # 相机展开卡片
│       │   ├── CameraControlsDialog.ets # 相机参数控制
│       │   ├── PolaroidEditor.ets       # 拍立得编辑
│       │   ├── StyleSelectorPanel.ets   # 相框选择
│       │   ├── WatermarkSettingsPanel.ets # 水印设置
│       │   └── OnboardingGuide.ets      # 首次引导
│       ├── service/           # 业务逻辑
│       │   ├── CameraService.ets        # 相机封装
│       │   ├── PolaroidService.ets      # 拍立得渲染
│       │   ├── ImageProcessor.ets       # 图像处理管线
│       │   ├── FilmSimulation.ets       # 胶片模拟算法
│       │   ├── FilterPreviewService.ets # 滤镜实时预览
│       │   ├── PhotoSaver.ets           # 相册存储
│       │   ├── PhotoStorageService.ets  # 照片管理
│       │   └── DeviceProfile.ets        # 设备适配
│       ├── models/            # 数据模型
│       │   └── PolaroidStyle.ets
│       └── utils/             # 工具函数
│           └── CameraUtils.ets
├── build-profile.json5        # 构建配置
├── oh-package.json5           # 包信息
└── hvigorfile.ts              # 构建入口
```

## 🚀 构建 & 安装

### 环境要求

- DevEco Studio 5.0+
- HarmonyOS SDK API 12
- 设备：HarmonyOS 5.0 真机（需支持灵动岛）

### 构建

```bash
# 在 DevEco Studio 中打开项目
# 选择 release target → Build → Build Hap(s)
# 产物：release/islandcam-release.hap
```

### 侧载安装

```bash
hdc install release/islandcam-release.hap
```

## 🧠 设计要点

### 灵动岛交互模型

```
    收起态 (126×38 dp)
         ↓ 下拉 > 80px
    拖拽态
         ↓ 继续下拉 > 300px
    展开态 (92% 屏宽卡片)
         ↓ 快门触发
    拍立得态 (70% 屏宽，3s 显影)
```

### 胶片模拟引擎

基于 HSL 色彩空间的多通道 LUT 映射，支持：
- 暖色柯达 Gold
- 冷调富士 Pro
- 黑白 Tri-X
- 褪色 Old Vibe

## 👤 作者

**高嵩** · QQ: 916867331

## 📄 许可

MIT License · 详见 [LICENSE](./LICENSE)

---

*Made with ❤️ for HarmonyOS*
