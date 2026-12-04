import 'package:flutter_test/flutter_test.dart';
import 'package:memgocached/core/openstack/openstack_key_classifier.dart';

void main() {
  test('准确识别常见 OpenStack Memcached 键', () {
    final tpl = OpenStackKeyClassifier.classify(
      ':1:template.cache.angular.d21293d3abcdef',
    );
    expect(tpl, isNotNull);
    expect(tpl!.component, 'Horizon');
    expect(tpl.category, '前端模板缓存');

    final session = OpenStackKeyClassifier.classify(
      ':1:django.contrib.sessions.cacheabc123',
    );
    expect(session, isNotNull);
    expect(session!.component, 'Horizon');
    expect(session.category, '登录会话');

    final token = OpenStackKeyClassifier.classify('tokens/a1b2c3d4e5');
    expect(token, isNotNull);
    expect(token!.component, 'Keystone');
    expect(token.category, '认证令牌缓存');

    final swift = OpenStackKeyClassifier.classify('container/demo/photos');
    expect(swift, isNotNull);
    expect(swift!.component, 'Swift');

    final custom = OpenStackKeyClassifier.classify('name');
    expect(custom, isNull);
  });
}
