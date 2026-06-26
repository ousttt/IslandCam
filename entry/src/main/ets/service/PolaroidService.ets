import { image } from '@kit.ImageKit';
import { fileIo } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'PolaroidService';
const LOG_DOMAIN: number = 0xFF00;

/**
 * 拍立得配置
 */
export interface PolaroidConfig {
  showDate: boolean;      // 是否在右下角显示日期
  customText: string;     // 自定义文字（底部白边居中显示）
}

/**
 * 将 PixelMap 保存到系统相册
 *
 * @param pixelMap  要保存的图片
 * @param context   UIAbilityContext
 * @returns 保存后的相册 URI
 */
export async function savePixelMapToAlbum(
  pixelMap: image.PixelMap,
  context: common.UIAbilityContext
): Promise<string> {
  // 编码为 JPEG
  const packer: image.ImagePacker = image.createImagePacker();
  const jpegData: ArrayBuffer = await packer.packing(pixelMap, {
    format: 'image/jpeg',
    quality: 92
  });
  packer.release();

  // 写入系统相册
  const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
  const newUri: string = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'jpg');
  const file: fileIo.File = await fileIo.open(newUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
  await fileIo.write(file.fd, jpegData);
  await fileIo.close(file.fd);

  hilog.info(LOG_DOMAIN, TAG, `拍立得照片已保存到相册: ${newUri}`);
  return newUri;
}
