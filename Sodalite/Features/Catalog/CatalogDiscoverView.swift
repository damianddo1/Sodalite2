import SwiftUI

struct CatalogDiscoverView: View {
    @Bindable var viewModel: CatalogViewModel
    var onSelect: (SeerrMedia) -> Void
    var onSelectFilter: (CatalogFilter) -> Void

    var body: some View {
        Group {
            #if os(tvOS)
            if let error = viewModel.errorMessage, viewModel.trending.items.isEmpty, !viewModel.isWaitingForDiscover {
                errorState(message: error)
            } else {
                // Rows and loader are both there from the start, out of sight: making them takes a moment,
                // which would fall into the page's fade.
                let isLoading = viewModel.isLoadingDiscover && viewModel.trending.items.isEmpty
                CatalogRowsPage(viewModel: viewModel, onSelect: onSelect, onSelectFilter: onSelectFilter)
                    .opacity(viewModel.isWaitingForDiscover ? 0 : 1)
                    .accessibilityHidden(viewModel.isWaitingForDiscover)
                    .overlay {
                        NexusLoader(.page, isActive: isLoading)
                            .opacity(isLoading ? 1 : 0)
                            .accessibilityHidden(!isLoading)
                    }
            }
            #else
            if viewModel.isWaitingForDiscover {
                NexusLoader(.page)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = viewModel.errorMessage, viewModel.trending.items.isEmpty {
                errorState(message: error)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 40) {
                        if !viewModel.trending.items.isEmpty {
                            SeerrHorizontalMediaRow(
                                title: "catalog.section.trending",
                                items: viewModel.trending.items,
                                isLoadingMore: viewModel.trending.isLoading,
                                onItemSelected: onSelect,
                                onNeedsMore: {
                                    Task { await viewModel.loadMore(row: .trending) }
                                }
                            )
                        }
                        if !viewModel.upcomingMovies.items.isEmpty {
                            SeerrHorizontalMediaRow(
                                title: "catalog.section.upcomingMovies",
                                items: viewModel.upcomingMovies.items,
                                isLoadingMore: viewModel.upcomingMovies.isLoading,
                                onItemSelected: onSelect,
                                onNeedsMore: {
                                    Task { await viewModel.loadMore(row: .upcomingMovies) }
                                }
                            )
                        }
                        if !viewModel.upcomingTV.items.isEmpty {
                            SeerrHorizontalMediaRow(
                                title: "catalog.section.upcomingShows",
                                items: viewModel.upcomingTV.items,
                                isLoadingMore: viewModel.upcomingTV.isLoading,
                                onItemSelected: onSelect,
                                onNeedsMore: {
                                    Task { await viewModel.loadMore(row: .upcomingTV) }
                                }
                            )
                        }
                        if !viewModel.popularMovies.items.isEmpty {
                            SeerrHorizontalMediaRow(
                                title: "catalog.section.popularMovies",
                                items: viewModel.popularMovies.items,
                                isLoadingMore: viewModel.popularMovies.isLoading,
                                onItemSelected: onSelect,
                                onNeedsMore: {
                                    Task { await viewModel.loadMore(row: .movies) }
                                }
                            )
                        }
                        if !viewModel.popularTV.items.isEmpty {
                            SeerrHorizontalMediaRow(
                                title: "catalog.section.popularShows",
                                items: viewModel.popularTV.items,
                                isLoadingMore: viewModel.popularTV.isLoading,
                                onItemSelected: onSelect,
                                onNeedsMore: {
                                    Task { await viewModel.loadMore(row: .tv) }
                                }
                            )
                        }
                        if !viewModel.movieGenres.isEmpty {
                            CatalogGenreRow(
                                titleKey: "catalog.section.movieGenres",
                                genres: viewModel.movieGenres,
                                kind: .movie,
                                onSelect: onSelectFilter
                            )
                        }
                        if !viewModel.tvGenres.isEmpty {
                            CatalogGenreRow(
                                titleKey: "catalog.section.tvGenres",
                                genres: viewModel.tvGenres,
                                kind: .tv,
                                onSelect: onSelectFilter
                            )
                        }
                        let visibleNetworks = viewModel.visibleNetworks
                        if !visibleNetworks.isEmpty {
                            CatalogProviderRow(
                                titleKey: "catalog.section.networks",
                                providers: visibleNetworks,
                                onSelect: { onSelectFilter(.network($0)) },
                                backdropFor: { provider in
                                    SeerrImageURL.backdrop(
                                        path: viewModel.networkBackdrops[provider.id],
                                        size: .covering(ImageWidth.wideCard))
                                }
                            )
                        }
                        let visibleStudios = viewModel.visibleStudios
                        if !visibleStudios.isEmpty {
                            CatalogProviderRow(
                                titleKey: "catalog.section.studios",
                                providers: visibleStudios,
                                onSelect: { provider in
                                    onSelectFilter(.movieStudio(id: provider.id, name: provider.name))
                                },
                                backdropFor: { provider in
                                    SeerrImageURL.backdrop(
                                        path: viewModel.studioBackdrops[provider.id],
                                        size: .covering(ImageWidth.wideCard))
                                }
                            )
                        }
                    }
                    .padding(.vertical, 40)
                }
                .drivesShellBar()
            }
            #endif
        }
    }

    private func errorState(message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await viewModel.loadDiscover() }
            } label: {
                Text("home.retry")
                    .font(.body)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 12)
            }
            .buttonStyle(SettingsTileButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }
}
