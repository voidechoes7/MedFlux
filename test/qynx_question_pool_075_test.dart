import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qynx_qbank/src/domain/qynx_catalog.dart';
import 'package:qynx_qbank/src/presentation/qynx_home.dart';
import 'package:qynx_qbank/src/presentation/qynx_appearance.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'qynx_cyber_flow_test.dart' as fixture;

Map<String,dynamic> poolCatalog()=>{
  'subjects':[{'id':1,'name':'Microbiology','questionCount':100},{'id':2,'name':'Physiology','questionCount':3559}],
  'systems':[{'id':10,'name':'Infections (Bacterial)','questionCount':60},{'id':11,'name':'Infections (Viral)','questionCount':40},{'id':12,'name':'Cardiovascular (Physiology)','questionCount':3559}],
  'subjectSystemCounts':[{'subjectId':1,'systemId':10,'questionCount':60},{'subjectId':1,'systemId':11,'questionCount':40},{'subjectId':2,'systemId':12,'questionCount':3559}],
  'availability':{'version':1,'total':3659,'answered':22,'reserved':18,'available':3619,
    'subjectSystemCounts':[
      {'subjectId':1,'systemId':10,'total':60,'answered':20,'reserved':0,'available':40},
      {'subjectId':1,'systemId':11,'total':40,'answered':2,'reserved':18,'available':20},
      {'subjectId':2,'systemId':12,'total':3559,'answered':0,'reserved':0,'available':3559},
    ]},
};
class PoolApi extends fixture.DashboardApi {
  bool missing=false;
  @override Future<Map<String,dynamic>> catalog() async {
    final result=poolCatalog();if(missing) result.remove('availability');return result;
  }
}
void main(){
  test('unused counts subtract unique answers and active reservations in each category intersection',(){
    final catalog=QynxCatalog(poolCatalog(),unusedOnly:true);
    expect(catalog.available({},{}),3619);
    expect(catalog.poolCount({}, {}, 'answered'),22);
    expect(catalog.poolCount({}, {}, 'reserved'),18);
    expect(catalog.available({1},{}),60);
    expect(catalog.available({1},{10}),40);
    expect(catalog.available({1},{11}),20);
    expect(catalog.available({2},{11}),0);
    expect(catalog.available({1,2},{10,12}),3599);
    expect(QynxCatalog(poolCatalog()).available({},{}),3659);
  });
  test('unknown availability never falls back to the complete bank',(){
    final data=poolCatalog()..remove('availability');
    final catalog=QynxCatalog(data,unusedOnly:true);
    expect(catalog.hasAvailability,false);expect(catalog.available({},{}),0);
  });
  testWidgets('builder shows account-specific remaining counts and refresh fails closed',(tester) async {
    tester.view.physicalSize=const Size(430,960);tester.view.devicePixelRatio=1;
    SharedPreferencesAsyncPlatform.instance=InMemorySharedPreferencesAsync.empty();
    final appearance=QynxAppearance(SharedPreferencesAsync());final api=PoolApi();
    await tester.pumpWidget(MaterialApp(builder:(c,child)=>QynxAppearanceScope(appearance:appearance,child:child!),home:QynxHome(api:api)));
    await tester.pumpAndSettle();await tester.tap(find.byTooltip('Start session'));await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('3619 unused questions'),150,scrollable:find.byType(Scrollable).first);
    expect(find.textContaining('22 answered · 18 reserved'),findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Start tutor block')).onPressed,isNotNull);
    api.missing=true;await tester.tap(find.byTooltip('Refresh'));await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Unused question counts are unavailable'),150,scrollable:find.byType(Scrollable).first);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton,'Start tutor block')).onPressed,isNull);
    expect(find.textContaining('3659 available questions'),findsNothing);
    expect(tester.takeException(),isNull);
    await tester.pumpWidget(const SizedBox.shrink());tester.view.resetPhysicalSize();tester.view.resetDevicePixelRatio();
  });
}
