/**
 * 拍立得相纸样式定义
 */
export class PolaroidStyle {
  // 样式ID
  id: string = '';
  // 样式名称
  name: string = '';
  // 样式描述
  description: string = '';
  
  // 边框参数
  borderTop: number = 48;        // 顶部边框宽度
  borderSide: number = 48;       // 左右边框宽度
  borderBottom: number = 208;    // 底部边框宽度（白边）
  
  // 颜色配置
  frameColor: string = '#FFFEF5';      // 边框底色
  frameGradient: string = '';          // 渐变色（可选）
  
  // 文字颜色
  dateColor: string = '#8B7355';        // 日期文字颜色
  customTextColor: string = '#5C3D2E';  // 自定义文字颜色
  
  // 特效
  hasVintageEffect: boolean = false;    // 复古效果
  hasFilmBorder: boolean = false;       // 胶片边框
  shadowColor: string = 'rgba(92,61,46,0.35)'; // 阴影颜色
}

/**
 * 预设相纸样式集合
 */
export class PolaroidStyles {
  // 经典白边
  static get CLASSIC(): PolaroidStyle {
    const style = new PolaroidStyle();
    style.id = 'classic';
    style.name = '经典白边';
    style.description = '传统拍立得风格';
    style.borderTop = 48;
    style.borderSide = 48;
    style.borderBottom = 208;
    style.frameColor = '#FFFEF5';
    style.dateColor = '#8B7355';
    style.customTextColor = '#5C3D2E';
    style.shadowColor = 'rgba(92,61,46,0.35)';
    return style;
  }
  
  // 复古米黄
  static get VINTAGE(): PolaroidStyle {
    const style = new PolaroidStyle();
    style.id = 'vintage';
    style.name = '复古米黄';
    style.description = '怀旧温暖色调';
    style.borderTop = 52;
    style.borderSide = 52;
    style.borderBottom = 220;
    style.frameColor = '#F5E6D3';
    style.dateColor = '#6B4423';
    style.customTextColor = '#4A3520';
    style.hasVintageEffect = true;
    style.shadowColor = 'rgba(107,68,35,0.4)';
    return style;
  }
  
  // 黑白胶片
  static get FILM(): PolaroidStyle {
    const style = new PolaroidStyle();
    style.id = 'film';
    style.name = '黑白胶片';
    style.description = '极简胶片风格';
    style.borderTop = 40;
    style.borderSide = 40;
    style.borderBottom = 180;
    style.frameColor = '#F0F0F0';
    style.dateColor = '#333333';
    style.customTextColor = '#1A1A1A';
    style.hasFilmBorder = true;
    style.shadowColor = 'rgba(0,0,0,0.3)';
    return style;
  }
  
  // 暖粉色调
  static get WARM_PINK(): PolaroidStyle {
    const style = new PolaroidStyle();
    style.id = 'warm_pink';
    style.name = '暖粉色调';
    style.description = '温柔浪漫气息';
    style.borderTop = 50;
    style.borderSide = 50;
    style.borderBottom = 210;
    style.frameColor = '#FFF0F5';
    style.dateColor = '#C48B9F';
    style.customTextColor = '#8B6B7A';
    style.shadowColor = 'rgba(196,139,159,0.35)';
    return style;
  }
  
  // 清新蓝调
  static get COOL_BLUE(): PolaroidStyle {
    const style = new PolaroidStyle();
    style.id = 'cool_blue';
    style.name = '清新蓝调';
    style.description = '清爽海洋风格';
    style.borderTop = 46;
    style.borderSide = 46;
    style.borderBottom = 200;
    style.frameColor = '#F0F8FF';
    style.dateColor = '#5B7C99';
    style.customTextColor = '#3D5A73';
    style.shadowColor = 'rgba(91,124,153,0.35)';
    return style;
  }
  
  // 森系绿意
  static get FOREST(): PolaroidStyle {
    const style = new PolaroidStyle();
    style.id = 'forest';
    style.name = '森系绿意';
    style.description = '自然清新风格';
    style.borderTop = 48;
    style.borderSide = 48;
    style.borderBottom = 205;
    style.frameColor = '#F5F9F0';
    style.dateColor = '#5B8C5A';
    style.customTextColor = '#3D6B3C';
    style.shadowColor = 'rgba(91,140,90,0.35)';
    return style;
  }
  
  // 获取所有样式
  static getAllStyles(): PolaroidStyle[] {
    const styles: PolaroidStyle[] = [
      PolaroidStyles.CLASSIC,
      PolaroidStyles.VINTAGE,
      PolaroidStyles.FILM,
      PolaroidStyles.WARM_PINK,
      PolaroidStyles.COOL_BLUE,
      PolaroidStyles.FOREST
    ];
    return styles;
  }
  
  // 根据ID获取样式
  static getStyleById(id: string): PolaroidStyle {
    const styles = PolaroidStyles.getAllStyles();
    for (let i = 0; i < styles.length; i++) {
      if (styles[i].id === id) {
        return styles[i];
      }
    }
    return PolaroidStyles.CLASSIC;
  }
}
