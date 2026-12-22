import { search, SearchQuery, SITE } from '../data/SiteApi';
import { InstallJob, job } from '../data/InstallJob';
import { SearchData, SiteApp, SiteTarget } from '../model/SiteApp';
import { AppRow } from '../components/AppRow';
import { AboutPage } from './AboutPage';
import { DetailPage } from './DetailPage';
import { SitePage } from './SitePage';

class Choice {
  code: string;
  label: Resource;

  constructor(code: string, label: Resource) {
    this.code = code;
    this.label = label;
  }
}

const TYPES: Choice[] = [
  new Choice('phone', $r('app.string.type_phone')),
  new Choice('tablet', $r('app.string.type_tablet')),
  new Choice('openharmony', $r('app.string.type_openharmony')),
  new Choice('', $r('app.string.type_all'))
];

const SORTS: Choice[] = [
  new Choice('new', $r('app.string.sort_new')),
  new Choice('updated', $r('app.string.sort_updated')),
  new Choice('downloads', $r('app.string.sort_downloads')),
  new Choice('name', $r('app.string.sort_name'))
];

@Entry
@ComponentV2
struct Index {
  @Local stack: NavPathStack = new NavPathStack();
  @Local job: InstallJob = job;
  @Local apps: SiteApp[] = [];
  @Local total: number = 0;
  @Local loading: boolean = false;
  @Local error: string = '';
  @Local type: string = 'phone';
  @Local sort: string = 'new';
  private text: string = '';
  private page: number = 0;
  private hasMore: boolean = true;
  private serial: number = 0;

  aboutToAppear(): void {
    this.reload();
  }

  private reload(): void {
    this.serial++;
    this.apps = [];
    this.total = 0;
    this.page = 0;
    this.hasMore = true;
    this.loading = false;
    this.loadNext();
  }

  private async loadNext(): Promise<void> {
    if (this.loading || !this.hasMore) {
      return;
    }
    const serial: number = this.serial;
    const query: SearchQuery = new SearchQuery();
    query.text = this.text;
    query.type = this.type;
    query.sort = this.sort;
    this.loading = true;
    this.error = '';
    try {
      const data: SearchData = await search(query, this.page + 1);
      if (serial !== this.serial) {
        return;
      }
      this.page++;
      this.hasMore = data.pagination.has_more && data.results.length > 0;
      this.total = data.pagination.total;
      this.job.lookUp(data.results.map((a: SiteApp) => a.package_name));
      // The list can shift between two pages; keep each app once.
      const known: Set<number> = new Set(this.apps.map((a: SiteApp) => a.id));
      this.apps = this.apps.concat(data.results.filter((a: SiteApp) => !known.has(a.id)));
    } catch (err) {
      if (serial === this.serial) {
        this.error = (err as Error).message;
      }
    } finally {
      if (serial === this.serial) {
        this.loading = false;
      }
    }
  }

  private sortLabel(): Resource {
    return (SORTS.find((s: Choice) => s.code === this.sort) ?? SORTS[0]).label;
  }

  @Builder
  routes(name: string, param: Object) {
    if (name === 'Detail') {
      DetailPage({ app: param as SiteApp })
    } else if (name === 'Site') {
      SitePage({ target: param as SiteTarget })
    } else if (name === 'About') {
      AboutPage()
    }
  }

  @Builder
  sortMenu() {
    Menu() {
      ForEach(SORTS, (choice: Choice) => {
        MenuItem({ content: choice.label })
          .selected(choice.code === this.sort)
          .onClick(() => {
            this.sort = choice.code;
            this.reload();
          })
      }, (choice: Choice) => choice.code)
    }
  }

  @Builder
  header() {
    Column({ space: 12 }) {
      Row() {
        Text($r('app.string.app_name'))
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.text'))
          .layoutWeight(1)
        Button($r('app.string.account'), { buttonStyle: ButtonStyleMode.TEXTUAL })
          .id('account')
          .fontColor($r('app.color.accent'))
          .onClick(() => this.stack.pushPathByName('Site', new SiteTarget(`${SITE}/login.php`, SITE, '')))
        Button($r('app.string.about'), { buttonStyle: ButtonStyleMode.TEXTUAL })
          .id('about')
          .fontColor($r('app.color.accent'))
          .onClick(() => this.stack.pushPathByName('About', new Object()))
      }
      .width('100%')

      Search({ placeholder: $r('app.string.search_hint') })
        .id('search')
        .width('100%')
        .height(44)
        .backgroundColor($r('app.color.field'))
        .onSubmit((value: string) => {
          this.text = value;
          this.reload();
        })
        .onChange((value: string) => {
          // Clearing the field goes back to the whole list.
          if (value === '' && this.text !== '') {
            this.text = '';
            this.reload();
          }
        })

      Row({ space: 8 }) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(TYPES, (choice: Choice) => {
              Text(choice.label)
                .fontSize(14)
                .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .borderRadius(18)
                .fontColor(this.type === choice.code ? Color.White : $r('app.color.text'))
                .backgroundColor(this.type === choice.code ? $r('app.color.accent') : $r('app.color.field'))
                .onClick(() => {
                  if (this.type !== choice.code) {
                    this.type = choice.code;
                    this.reload();
                  }
                })
            }, (choice: Choice) => `type-${choice.code}`)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .align(Alignment.Start)
        .layoutWeight(1)

        Row({ space: 4 }) {
          Text(this.sortLabel()).fontSize(14).fontColor($r('app.color.accent'))
          Text('▾').fontSize(14).fontColor($r('app.color.accent'))
        }
        .id('sort')
        .padding(8)
        .bindMenu(this.sortMenu())
      }
      .width('100%')
    }
    .padding({ left: 16, right: 16, top: 12, bottom: 8 })
  }

  @Builder
  footer() {
    Column({ space: 8 }) {
      if (this.loading) {
        LoadingProgress().width(32).height(32).color($r('app.color.accent'))
      } else if (this.error !== '') {
        Text($r('app.string.error_list', this.error))
          .fontSize(14)
          .fontColor($r('app.color.error'))
          .textAlign(TextAlign.Center)
        Button($r('app.string.retry')).backgroundColor($r('app.color.accent')).onClick(() => {
          this.loadNext();
        })
      } else if (this.apps.length === 0) {
        Text($r('app.string.no_results')).fontSize(14).fontColor($r('app.color.text_dim'))
      }
    }
    .width('100%')
    .padding(20)
  }

  build() {
    Navigation(this.stack) {
      Column() {
        this.header()
        List() {
          if (this.total > 0) {
            ListItem() {
              Text($r('app.string.result_count', this.total))
                .fontSize(12)
                .fontColor($r('app.color.text_dim'))
                .padding({ left: 16, top: 4, bottom: 4 })
            }
          }
          Repeat<SiteApp>(this.apps)
            .each((row: RepeatItem<SiteApp>) => {
              ListItem() {
                AppRow({ app: row.item, installedVersion: this.job.installed.get(row.item.package_name) ?? '' })
              }
              .onClick(() => this.stack.pushPathByName('Detail', row.item))
            })
            .key((app: SiteApp) => `${app.id}`)
            .virtualScroll()
          ListItem() {
            this.footer()
          }
        }
        .id('appList')
        .width('100%')
        .layoutWeight(1)
        .edgeEffect(EdgeEffect.Spring)
        .onReachEnd(() => {
          if (this.error === '') {
            this.loadNext();
          }
        })
      }
      .width('100%')
      .height('100%')
    }
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
    .navDestination(this.routes)
    .backgroundColor($r('app.color.background'))
  }
}
