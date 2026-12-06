/// OpenStack 缓存键的识别结果，面向专科学生提供简明直白的中文说明。
class OpenStackKeyInfo {
  const OpenStackKeyInfo({
    required this.component,
    required this.category,
    required this.description,
    required this.teachingTip,
  });

  /// 所属 OpenStack 组件名（如 Horizon、Keystone、Nova 等）。
  final String component;

  /// 简短的缓存用途分类（如 前端模板缓存、登录会话、认证令牌缓存）。
  final String category;

  /// 一句话大白话作用说明。
  final String description;

  /// 简短实验提示。
  final String teachingTip;

  /// 列表徽章展示文案。
  String get badgeText => '$component · $category';
}

/// 纯本地规则的 OpenStack Memcached 键识别器。
class OpenStackKeyClassifier {
  OpenStackKeyClassifier._();

  static final RegExp _djangoVersionPrefix = RegExp(r'^:\d+:');

  /// 根据 Key 名称识别是否属于常见 OpenStack 组件缓存；不匹配时返回 null。
  static OpenStackKeyInfo? classify(String rawKey) {
    final key = rawKey.trim();
    if (key.isEmpty) return null;
    final lower = key.toLowerCase();

    // 1. Horizon (Django) 控制台缓存
    if (lower.contains('django.contrib.sessions.cache')) {
      return const OpenStackKeyInfo(
        component: 'Horizon',
        category: '登录会话',
        description: '存的是网页控制台的登录状态。',
        teachingTip: '删掉后刷新网页，账号会直接退出登录。',
      );
    }
    if (lower.contains('template.cache.')) {
      return const OpenStackKeyInfo(
        component: 'Horizon',
        category: '前端模板缓存',
        description: '存的是控制台网页模板，用来加快打开速度。',
        teachingTip: '删掉后刷新网页，系统会自动重新生成。',
      );
    }
    if (lower.contains('views.decorators.cache.')) {
      return const OpenStackKeyInfo(
        component: 'Horizon',
        category: '页面视图缓存',
        description: '存的是控制台页面结果，让网页加载更快。',
        teachingTip: '可修改过期时间，观察页面何时重新生成。',
      );
    }
    if (_djangoVersionPrefix.hasMatch(key) ||
        lower.startsWith('django.') ||
        lower.contains('horizon')) {
      return const OpenStackKeyInfo(
        component: 'Horizon',
        category: '框架缓存',
        description: '网页控制台自动写入的临时缓存。',
        teachingTip: '开头的 ":1:" 是缓存版本号。',
      );
    }

    // 2. Keystone 身份认证与各服务鉴权中间件
    if (lower.startsWith('tokens/') ||
        lower.startsWith('token-') ||
        lower.startsWith('token_') ||
        lower.contains('auth_token')) {
      return const OpenStackKeyInfo(
        component: 'Keystone',
        category: '认证令牌缓存',
        description: '存的是登录通行证（Token），不用每次都查数据库。',
        teachingTip: '在控制台做一次操作后刷新列表，可看到新记录。',
      );
    }
    if (lower.contains('revocation') || lower.contains('revoked')) {
      return const OpenStackKeyInfo(
        component: 'Keystone',
        category: '令牌吊销列表',
        description: '记录已注销或过期的通行证，防止继续使用。',
        teachingTip: '退出登录时，系统会更新这条记录。',
      );
    }
    if (lower.contains('keystone') || lower.contains('fernet')) {
      return const OpenStackKeyInfo(
        component: 'Keystone',
        category: '身份与目录缓存',
        description: '存的是账号、角色权限和服务地址信息。',
        teachingTip: '放进缓存后，权限检查会快很多。',
      );
    }

    // 3. oslo.cache / dogpile.cache
    if (lower.contains('oslo.cache') || lower.contains('dogpile')) {
      return const OpenStackKeyInfo(
        component: 'OpenStack',
        category: 'oslo.cache 通用缓存',
        description: 'OpenStack 各组件共用的临时缓存数据。',
        teachingTip: '用来减少数据库查询压力。',
      );
    }

    // 4. Swift 对象存储
    if (lower.startsWith('account/') ||
        lower.startsWith('container/') ||
        lower.startsWith('swift')) {
      return const OpenStackKeyInfo(
        component: 'Swift',
        category: '对象存储元数据',
        description: '存的是对象存储的账户和容器信息。',
        teachingTip: '让文件查找更快，减少读硬盘次数。',
      );
    }

    // 5. 其余核心 OpenStack 组件
    if (lower.contains('nova')) {
      return const OpenStackKeyInfo(
        component: 'Nova',
        category: '计算服务缓存',
        description: '存的是云主机缓存（如网页远程桌面 VNC 凭据）。',
        teachingTip: '打开云主机控制台时，会自动生成临时记录。',
      );
    }
    if (lower.contains('neutron')) {
      return const OpenStackKeyInfo(
        component: 'Neutron',
        category: '网络服务缓存',
        description: '存的是虚拟网络信息和认证缓存。',
        teachingTip: '让查看网络、子网等页面响应更快。',
      );
    }
    if (lower.contains('glance')) {
      return const OpenStackKeyInfo(
        component: 'Glance',
        category: '镜像服务缓存',
        description: '存的是系统镜像信息缓存。',
        teachingTip: '查看镜像列表或建云主机选镜像时会用到。',
      );
    }
    if (lower.contains('cinder')) {
      return const OpenStackKeyInfo(
        component: 'Cinder',
        category: '块存储缓存',
        description: '存的是云硬盘信息和认证缓存。',
        teachingTip: '查看或挂载云硬盘时会用到。',
      );
    }
    if (lower.contains('heat')) {
      return const OpenStackKeyInfo(
        component: 'Heat',
        category: '编排服务缓存',
        description: '存的是资源编排任务的临时缓存。',
        teachingTip: '加快批量创建资源时的权限验证。',
      );
    }
    if (lower.contains('placement')) {
      return const OpenStackKeyInfo(
        component: 'Placement',
        category: '资源调度缓存',
        description: '存的是服务器 CPU、内存等剩余资源信息。',
        teachingTip: '帮系统快速挑出空闲服务器来建云主机。',
      );
    }

    return null;
  }
}
