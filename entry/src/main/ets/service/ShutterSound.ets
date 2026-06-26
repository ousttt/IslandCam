import { media } from '@kit.MediaKit';
import { audio } from '@kit.AudioKit';
import { common } from '@kit.AbilityKit';
import { resourceManager } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'ShutterSound';
const LOG_DOMAIN: number = 0xFF00;

/**
 * 快门声服务
 *
 * 使用 SoundPool 播放快门音效——低延迟、适合短音效。
 * 初始化时预加载 rawfile/shutter.mp3，拍照时直接 play()。
 */
export class ShutterSound {
  private soundPool: media.SoundPool | null = null;
  private soundId: number = -1;
  private loaded: boolean = false;
  private loadPromise: Promise<void> | null = null;

  /**
   * 初始化并预加载快门声
   */
  async init(context: common.UIAbilityContext): Promise<void> {
    // 保存加载Promise，确保play()可以等待加载完成
    this.loadPromise = this.doInit(context);
    await this.loadPromise;
  }

  private async doInit(context: common.UIAbilityContext): Promise<void> {
    try {
      // 音频渲染信息：STREAM_USAGE_MUSIC 混音模式，不打断其他音频
      const rendererInfo: audio.AudioRendererInfo = {
        usage: audio.StreamUsage.STREAM_USAGE_MUSIC,
        rendererFlags: 1
      };

      // 创建 SoundPool（异步方法）
      this.soundPool = await media.createSoundPool(1, rendererInfo);

      // 从 rawfile 获取 fd 并加载
      const resMgr: resourceManager.ResourceManager = context.resourceManager;
      const rawFd: resourceManager.RawFileDescriptor = await resMgr.getRawFd('shutter.mp3');
      const uri: string = `fd://${rawFd.fd.toString()}`;
      this.soundId = await this.soundPool.load(uri);

      // 等待加载完成（SoundPool.load 返回后即表示加载完成）
      this.loaded = true;
      hilog.info(LOG_DOMAIN, TAG, `快门声加载完成，soundId=${this.soundId}`);
    } catch (err) {
      hilog.error(LOG_DOMAIN, TAG, `快门声初始化失败: ${JSON.stringify(err)}`);
      this.loaded = false;
    }
  }

  /**
   * 播放快门声（确保加载完成后再播放）
   */
  async play(): Promise<void> {
    // 等待初始化完成
    if (this.loadPromise) {
      await this.loadPromise;
    }

    if (!this.loaded || !this.soundPool || this.soundId < 0) {
      hilog.warn(LOG_DOMAIN, TAG, '快门声未就绪，跳过播放');
      return;
    }

    try {
      const params: media.PlayParameters = {
        loop: 0,                                          // 不循环
        rate: audio.AudioRendererRate.RENDER_RATE_NORMAL,  // 正常速度
        leftVolume: 1.0,                                  // 左声道满音量
        rightVolume: 1.0,                                 // 右声道满音量
        priority: 0
      };
      this.soundPool.play(this.soundId, params);
      hilog.info(LOG_DOMAIN, TAG, '快门声播放成功');
    } catch (err) {
      hilog.warn(LOG_DOMAIN, TAG, `播放快门声失败: ${JSON.stringify(err)}`);
    }
  }

  /**
   * 释放资源
   */
  release(): void {
    if (this.soundPool) {
      try {
        if (this.soundId >= 0) {
          this.soundPool.unload(this.soundId);
        }
        this.soundPool.off('loadComplete');
        this.soundPool.off('playFinished');
        this.soundPool.off('error');
        this.soundPool.release();
      } catch (_e) {
        // 忽略释放错误
      }
      this.soundPool = null;
    }
    this.loaded = false;
    this.soundId = -1;
    this.loadPromise = null;
  }
}
