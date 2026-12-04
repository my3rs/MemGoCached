/// OpenStack 缓存键的识别结果，用于面向学生的教学标识与解释。
class OpenStackKeyInfo {
  const OpenStackKeyInfo({
    required this.component,
    required this.category,
    required this.description,
    required this.teachingTip,
  });

  /// 所属 OpenStack 组件名（如 Horizon、Keystone、Nova 等）。
  final String component;

  /// 简短的缓存用途分类（如 前端模板缓存、登录会话、认证令牌）。
  final String category;

  /// 面向学生的中文作用说明。
  final String description;

  /// 课堂演示与实验提示。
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
        description: '保存用户登录 OpenStack Dashboard (Horizon) 后的会话状态、当前项目与认证凭据。',
        teachingTip: '删除此键后刷新 Horizon 浏览器页面，用户会被强制退出登录，可演示会话缓存机制。',
      );
    }
    if (lower.contains('template.cache.')) {
      return const OpenStackKeyInfo(
        component: 'Horizon',
        category: '前端模板缓存',
        description: '缓存 Horizon (Django / Angular) 页面模板片段，减少重复渲染开销。',
        teachingTip: '删除此键后刷新控制台页面，Horizon 会重新编译并写回该缓存项。',
      );
    }
    if (lower.contains('views.decorators.cache.')) {
      return const OpenStackKeyInfo(
        component: 'Horizon',
        category: '页面视图缓存',
        description: '缓存 Horizon 控制台视图的 HTTP 响应结果，加快频繁访问页面的加载速度。',
        teachingTip: '可用于观察页面级缓存的过期时间（TTL）与命中率变化。',
      );
    }
    if (_djangoVersionPrefix.hasMatch(key) ||
        lower.startsWith('django.') ||
        lower.contains('horizon')) {
      return const OpenStackKeyInfo(
        component: 'Horizon',
        category: '框架缓存',
        description: 'Horizon 控制台（Django 缓存后端，带 :版本: 前缀）写入的通用缓存数据。',
        teachingTip: '前缀中的 ":1:" 是 Django KEY_PREFIX / VERSION 机制，用于平滑升级缓存格式。',
      );
    }

    // 2. Keystone 身份认证与各服务鉴权中间件 (keystonemiddleware)
    if (lower.startsWith('tokens/') ||
        lower.startsWith('token-') ||
        lower.startsWith('token_') ||
        lower.contains('auth_token')) {
      return const OpenStackKeyInfo(
        component: 'Keystone',
        category: '认证令牌缓存',
        description: '缓存已校验通过的 OpenStack Token 信息，避免 Nova/Glance/Neutron 每次请求都重复校验数据库。',
        teachingTip: '在 OpenStack 中执行一次 CLI 或页面操作后刷新列表，可观察新的 Token 缓存产生。',
      );
    }
    if (lower.contains('revocation') || lower.contains('revoked')) {
      return const OpenStackKeyInfo(
        component: 'Keystone',
        category: '令牌吊销列表',
        description: '缓存已失效或被注销的 Token 吊销记录，供各服务快速拦截过期凭据。',
        teachingTip: '用户登出或管理员撤销 Token 时，Keystone 会更新此缓存。',
      );
    }
    if (lower.contains('keystone') || lower.contains('fernet')) {
      return const OpenStackKeyInfo(
        component: 'Keystone',
        category: '身份与目录缓存',
        description: 'Keystone 缓存的用户、项目、角色权限或服务目录（Service Catalog）数据。',
        teachingTip: 'Keystone 默认通过 oslo.cache 将热点鉴权元数据缓存在 Memcached 中。',
      );
    }

    // 3. oslo.cache / dogpile.cache（OpenStack 公共缓存库）
    if (lower.contains('oslo.cache') || lower.contains('dogpile')) {
      return const OpenStackKeyInfo(
        component: 'OpenStack',
        category: 'oslo.cache 通用缓存',
        description: 'OpenStack 公共缓存框架（oslo.cache / dogpile.cache）生成的元数据缓存键。',
        teachingTip: 'OpenStack 各服务均通过 oslo.cache 统一接入 Memcached。',
      );
    }

    // 4. Swift 对象存储常见前缀
    if (lower.startsWith('account/') ||
        lower.startsWith('container/') ||
        lower.startsWith('swift')) {
      return const OpenStackKeyInfo(
        component: 'Swift',
        category: '对象存储元数据',
        description: 'Swift 代理节点缓存的账户（Account）或容器（Container）元数据与访问策略。',
        teachingTip: 'Swift 高度依赖 Memcached 加速对象定位，减少后端磁盘查询。',
      );
    }

    // 5. 其余核心 OpenStack 组件前缀
    if (lower.contains('nova')) {
      return const OpenStackKeyInfo(
        component: 'Nova',
        category: '计算服务缓存',
        description: 'Nova 计算服务写入的控制台令牌（如 noVNC）或元数据缓存。',
        teachingTip: '打开云主机 VNC 控制台时，Nova 会在此写入短期有效的访问令牌。',
      );
    }
    if (lower.contains('neutron')) {
      return const OpenStackKeyInfo(
        component: 'Neutron',
        category: '网络服务缓存',
        description: 'Neutron 网络服务缓存的鉴权令牌或网络拓扑元数据。',
        teachingTip: '网络资源查询频繁时，缓存可显著降低 API 响应延迟。',
      );
    }
    if (lower.contains('glance')) {
      return const OpenStackKeyInfo(
        component: 'Glance',
        category: '镜像服务缓存',
        description: 'Glance 镜像服务缓存的鉴权或镜像元数据信息。',
        teachingTip: '用于加速镜像列表查询与创建实例时的镜像元数据读取。',
      );
    }
    if (lower.contains('cinder')) {
      return const OpenStackKeyInfo(
        component: 'Cinder',
        category: '块存储缓存',
        description: 'Cinder 块存储服务缓存的鉴权或云硬盘元数据信息。',
        teachingTip: '用于加速卷查询与挂载流程中的鉴权校验。',
      );
    }
    if (lower.contains('heat')) {
      return const OpenStackKeyInfo(
        component: 'Heat',
        category: '编排服务缓存',
        description: 'Heat 编排服务缓存的栈（Stack）或模板鉴权信息。',
        teachingTip: '用于加速编排任务执行过程中的跨服务调用鉴权。',
      );
    }
    if (lower.contains('placement')) {
      return const OpenStackKeyInfo(
        component: 'Placement',
        category: '资源调度缓存',
        description: 'Placement 资源追踪服务缓存的鉴权或资源提供者信息。',
        teachingTip: '配合 Nova 调度器快速完成宿主机资源匹配。',
      );
    }

    return null;
  }
}
